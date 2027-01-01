import AppKit
import Foundation

// MARK: - Private Helpers (Scoped to Shard_INV_009)

private enum INV009RepoLocator {
    static func findRepoRoot() -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
                return cur
            }
            cur.deleteLastPathComponent()
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
            return cwd
        }
        return nil
    }
}

private enum INV009PatchVerifier {
    static func extractPatchedFile(named repoRelativePath: String, from patchText: String) -> String? {
        let marker = "+++ b/\(repoRelativePath)\n"
        guard let markerRange = patchText.range(of: marker) else { return nil }
        let afterMarker = patchText[markerRange.upperBound...]
        guard let firstHunkEnd = afterMarker.firstIndex(of: "\n") else { return nil }
        let hunkHeader = afterMarker[..<firstHunkEnd]
        guard hunkHeader.hasPrefix("@@ ") else { return nil }

        let bodyStart = afterMarker.index(after: firstHunkEnd)
        let remaining = afterMarker[bodyStart...]
        let fileEnd = remaining.range(of: "\ndiff --git ")?.lowerBound
            ?? remaining.range(of: "\n--- ")?.lowerBound
            ?? remaining.endIndex

        let body = remaining[..<fileEnd]
        var lines: [String] = []
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: false) {
            if rawLine.hasPrefix("+") {
                lines.append(String(rawLine.dropFirst()))
            } else if rawLine.hasPrefix(" ") {
                lines.append(String(rawLine.dropFirst()))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func extractFunctionBody(signaturePrefix: String, from text: String) -> String? {
        guard let sigRange = text.range(of: signaturePrefix) else { return nil }
        let tail = text[sigRange.lowerBound...]
        guard let openBrace = tail.firstIndex(of: "{") else { return nil }
        var depth = 0
        var idx = openBrace
        while idx < tail.endIndex {
            let ch = tail[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return String(tail[sigRange.lowerBound...idx])
                }
            }
            idx = tail.index(after: idx)
        }
        return nil
    }

    static func verifyParityAndBridgeChecks() throws {
        guard let root = INV009RepoLocator.findRepoRoot() else {
            try ptkFail("Unable to locate Safarium repository root for INV-009 patch parity verification")
        }
        let headerURL = root.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h")
        let patchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")

        let headerText = try String(contentsOf: headerURL, encoding: .utf8)
        let patchText = try String(contentsOf: patchURL, encoding: .utf8)

        guard let patchedHeader = extractPatchedFile(named: "chrome/browser/ui/safarium/safarium_chrome_abi.h", from: patchText) else {
            try ptkFail("Failed to extract chrome/browser/ui/safarium/safarium_chrome_abi.h from safarium-chrome-bridge-sources.patch")
        }
        try ptkAssert(
            patchedHeader == headerText,
            "safarium_chrome_abi.h in patch diverges from Sources/NativeChromiumABI/SafariumChromeABI.h (patchLen=\(patchedHeader.count), headerLen=\(headerText.count))"
        )

        guard let buildHostBody = extractFunctionBody(
            signaturePrefix: "SafariumHostAPI SafariumChromeBridgeImpl::BuildHostAPI()",
            from: patchText
        ) else {
            try ptkFail("Could not locate SafariumChromeBridgeImpl::BuildHostAPI() in patch")
        }
        try ptkAssert(
            buildHostBody.contains("api.abi_version = SAFARIUM_ABI_VERSION;") &&
            buildHostBody.contains("api.struct_size = static_cast<uint32_t>(sizeof(SafariumHostAPI));"),
            "BuildHostAPI() must initialize both api.abi_version and api.struct_size = sizeof(SafariumHostAPI)"
        )

        guard let ensureBody = extractFunctionBody(
            signaturePrefix: "bool SafariumChromeBridgeImpl::EnsureFrameworkLoaded()",
            from: patchText
        ) else {
            try ptkFail("Could not locate SafariumChromeBridgeImpl::EnsureFrameworkLoaded() in patch")
        }
        try ptkAssert(
            ensureBody.contains("SafariumUIAPI ui_api = {};"),
            "EnsureFrameworkLoaded() must zero-initialize SafariumUIAPI ui_api = {}"
        )
        try ptkAssert(
            ensureBody.contains("ui_api.abi_version != SAFARIUM_ABI_VERSION"),
            "EnsureFrameworkLoaded() must reject ui_api.abi_version != SAFARIUM_ABI_VERSION"
        )
        let checksStructSize = ensureBody.contains("ui_api.struct_size < sizeof(SafariumUIAPI)")
            || ensureBody.contains("ui_api.struct_size != sizeof(SafariumUIAPI)")
        try ptkAssert(
            checksStructSize,
            "EnsureFrameworkLoaded() must reject truncated ui_api.struct_size (< sizeof(SafariumUIAPI) or != sizeof(SafariumUIAPI))"
        )
        try ptkAssert(
            ensureBody.contains("dlclose(handle)"),
            "EnsureFrameworkLoaded() must dlclose(handle) when ABI validation fails"
        )
    }
}

private func isZeroedUIAPI(_ api: SafariumUIAPI) -> Bool {
    var copy = api
    return withUnsafeBytes(of: &copy) { raw in
        raw.allSatisfy { $0 == 0 }
    }
}

@MainActor
private func verifyExhaustiveBoundaries() throws {
    let expectedHostSize = UInt32(MemoryLayout<SafariumHostAPI>.size)
    let expectedUISize = UInt32(MemoryLayout<SafariumUIAPI>.size)

    try ptkAssert(SAFARIUM_ABI_VERSION == 1, "Expected SAFARIUM_ABI_VERSION == 1, got \(SAFARIUM_ABI_VERSION)")
    try ptkAssert(expectedHostSize > 8, "SafariumHostAPI size unexpectedly small: \(expectedHostSize)")
    try ptkAssert(expectedUISize > 16, "SafariumUIAPI size unexpectedly small: \(expectedUISize)")
    try ptkAssert(MemoryLayout<SafariumHostAPI>.offset(of: \SafariumHostAPI.abi_version) == 0, "SafariumHostAPI.abi_version must be at offset 0")
    try ptkAssert(MemoryLayout<SafariumHostAPI>.offset(of: \SafariumHostAPI.struct_size) == 4, "SafariumHostAPI.struct_size must be at offset 4")
    try ptkAssert(MemoryLayout<SafariumUIAPI>.offset(of: \SafariumUIAPI.abi_version) == 0, "SafariumUIAPI.abi_version must be at offset 0")
    try ptkAssert(MemoryLayout<SafariumUIAPI>.offset(of: \SafariumUIAPI.struct_size) == 4, "SafariumUIAPI.struct_size must be at offset 4")

    let boundaryVersions: [UInt32] = [0, 1, 2, 3, 255, 0xFFFF, UInt32.max - 1, UInt32.max]

    // Exhaustive struct_size sweep over [0, expectedHostSize + 64] for SafariumHostAPI
    for ver in boundaryVersions {
        for sz in UInt32(0)...(expectedHostSize + 64) {
            var host = SafariumHostAPI()
            host.abi_version = ver
            host.struct_size = sz
            let expected = (ver == SAFARIUM_ABI_VERSION && sz == expectedHostSize)
            let actual = NativeChromiumEngineAdapter.validateHostABI(host)
            try ptkAssert(
                actual == expected,
                "validateHostABI(\(ver), \(sz)) returned \(actual), expected \(expected)"
            )
        }
    }

    // Exhaustive struct_size sweep over [0, expectedUISize + 64] for SafariumUIAPI
    for ver in boundaryVersions {
        for sz in UInt32(0)...(expectedUISize + 64) {
            var ui = SafariumUIAPI()
            ui.abi_version = ver
            ui.struct_size = sz
            let expected = (ver == SAFARIUM_ABI_VERSION && sz == expectedUISize)
            let actual = NativeChromiumEngineAdapter.validateUIABI(ui)
            try ptkAssert(
                actual == expected,
                "validateUIABI(\(ver), \(sz)) returned \(actual), expected \(expected)"
            )
        }
    }

    // NULL pointer contracts for SafariumUIEntryPoint
    var validHost = SafariumHostAPI()
    validHost.abi_version = SAFARIUM_ABI_VERSION
    validHost.struct_size = expectedHostSize
    var scratchUI = SafariumUIAPI()

    try ptkAssert(!SafariumUIEntryPoint(nil, nil), "SafariumUIEntryPoint(nil, nil) must return false")
    try ptkAssert(!SafariumUIEntryPoint(&validHost, nil), "SafariumUIEntryPoint(&host, nil) must return false")
    try ptkAssert(!SafariumUIEntryPoint(nil, &scratchUI), "SafariumUIEntryPoint(nil, &ui) must return false")
    try ptkAssert(isZeroedUIAPI(scratchUI), "SafariumUIEntryPoint(nil, &ui) must not mutate outUIAPI")

    // Entry point rejection across all bad (abi_version, struct_size) boundary cases
    let hostSizeBoundaries: [UInt32] = [
        0, 1, 4, 7, 8,
        expectedHostSize / 2,
        expectedHostSize - 8,
        expectedHostSize - 1,
        expectedHostSize,
        expectedHostSize + 1,
        expectedHostSize + 8,
        UInt32.max,
    ]
    for ver in boundaryVersions {
        for sz in hostSizeBoundaries where !(ver == SAFARIUM_ABI_VERSION && sz == expectedHostSize) {
            var badHost = SafariumHostAPI()
            badHost.abi_version = ver
            badHost.struct_size = sz
            var outUI = SafariumUIAPI()
            let ok = SafariumUIEntryPoint(&badHost, &outUI)
            try ptkAssert(!ok, "SafariumUIEntryPoint unexpectedly accepted abi_version=\(ver) struct_size=\(sz)")
            try ptkAssert(isZeroedUIAPI(outUI), "Rejected SafariumUIEntryPoint must leave outUIAPI untouched")
        }
    }

    // Positive entry point handshake + clean teardown
    var outUI = SafariumUIAPI()
    let accepted = SafariumUIEntryPoint(&validHost, &outUI)
    try ptkAssert(accepted, "SafariumUIEntryPoint rejected valid SafariumHostAPI (v=\(validHost.abi_version), size=\(validHost.struct_size))")
    try ptkAssert(outUI.abi_version == SAFARIUM_ABI_VERSION, "Returned SafariumUIAPI abi_version=\(outUI.abi_version) != \(SAFARIUM_ABI_VERSION)")
    try ptkAssert(outUI.struct_size == expectedUISize, "Returned SafariumUIAPI struct_size=\(outUI.struct_size) != \(expectedUISize)")
    try ptkAssert(NativeChromiumEngineAdapter.validateUIABI(outUI), "Returned SafariumUIAPI failed validateUIABI")
    try ptkAssert(outUI.user_data != nil, "Returned SafariumUIAPI must populate non-NULL user_data")
    try ptkAssert(outUI.on_engine_ready != nil && outUI.on_browser_created != nil && outUI.on_shutdown != nil, "Returned SafariumUIAPI missing required callbacks")
    outUI.on_shutdown?(outUI.user_data)
}

private func generateRandomVersionAndSize(
    prng: inout SplitMix64,
    expectedSize: UInt32
) -> (abiVersion: UInt32, structSize: UInt32) {
    let ver: UInt32
    switch prng.nextInt(in: 0...9) {
    case 0...3:
        ver = SAFARIUM_ABI_VERSION
    case 4:
        ver = 0
    case 5:
        ver = 2
    case 6:
        ver = UInt32.max
    default:
        let raw = UInt32(truncatingIfNeeded: prng.nextUInt64())
        ver = raw == SAFARIUM_ABI_VERSION ? raw &+ 1 : raw
    }

    let size: UInt32
    switch prng.nextInt(in: 0...9) {
    case 0...2:
        size = UInt32(prng.nextInt(in: 0..<Int(expectedSize))) // truncated
    case 3...4:
        size = expectedSize
    case 5...6:
        size = expectedSize &+ UInt32(prng.nextInt(in: 1...4096)) // extended
    case 7:
        size = 0
    case 8:
        size = UInt32.max
    default:
        size = UInt32(truncatingIfNeeded: prng.nextUInt64())
    }
    return (ver, size)
}

// MARK: - Shard Registration

@MainActor
final class Shard_INV_009: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantProof(
            invId: "INV-009",
            title: "C ABI version == SAFARIUM_ABI_VERSION and struct_size compatibility check across Swift & C++",
            verify: { prng, trial in
                if trial == 0 {
                    try INV009PatchVerifier.verifyParityAndBridgeChecks()
                    try verifyExhaustiveBoundaries()
                }

                let expectedHostSize = UInt32(MemoryLayout<SafariumHostAPI>.size)
                let expectedUISize = UInt32(MemoryLayout<SafariumUIAPI>.size)

                // Randomized host ABI compatibility sweep + SafariumUIEntryPoint rejection
                for _ in 0..<8 {
                    let pair = generateRandomVersionAndSize(prng: &prng, expectedSize: expectedHostSize)
                    var host = SafariumHostAPI()
                    host.abi_version = pair.abiVersion
                    host.struct_size = pair.structSize
                    let shouldPass = (pair.abiVersion == SAFARIUM_ABI_VERSION && pair.structSize == expectedHostSize)
                    try ptkAssert(
                        NativeChromiumEngineAdapter.validateHostABI(host) == shouldPass,
                        "validateHostABI mismatch for (ver=\(pair.abiVersion), size=\(pair.structSize))"
                    )
                    if !shouldPass {
                        var outUI = SafariumUIAPI()
                        let ok = SafariumUIEntryPoint(&host, &outUI)
                        try ptkAssert(
                            !ok && isZeroedUIAPI(outUI),
                            "SafariumUIEntryPoint failed to reject (ver=\(pair.abiVersion), size=\(pair.structSize))"
                        )
                    }
                }

                // Randomized UI ABI compatibility sweep
                for _ in 0..<8 {
                    let pair = generateRandomVersionAndSize(prng: &prng, expectedSize: expectedUISize)
                    var ui = SafariumUIAPI()
                    ui.abi_version = pair.abiVersion
                    ui.struct_size = pair.structSize
                    let shouldPass = (pair.abiVersion == SAFARIUM_ABI_VERSION && pair.structSize == expectedUISize)
                    try ptkAssert(
                        NativeChromiumEngineAdapter.validateUIABI(ui) == shouldPass,
                        "validateUIABI mismatch for (ver=\(pair.abiVersion), size=\(pair.structSize))"
                    )
                }
            }
        )
    }
}
