import Foundation

// MARK: - Private Helpers (Scoped to INV_006)

private func inv006SettingsEqualIgnoringToolbarIDs(_ a: BrowserSettings, _ b: BrowserSettings) -> Bool {
    var ac = a
    var bc = b
    ac.toolbarConfig = ToolbarConfig(items: [], showIconLabels: a.toolbarConfig.showIconLabels)
    bc.toolbarConfig = ToolbarConfig(items: [], showIconLabels: b.toolbarConfig.showIconLabels)
    return ac == bc && a.toolbarConfig.items.map(\.kind) == b.toolbarConfig.items.map(\.kind)
}

private func inv006VerifyExhaustiveBaseline(decoder: JSONDecoder) throws {
    // 1. StartPageConfig: exhaustive 2^5 x 2^5 = 1024 subsets with duplicates & unknowns
    let allSections = StartPageSectionKind.allCases
    for orderMask in 0..<(1 << allSections.count) {
        var orderArr: [Any] = []
        for (i, s) in allSections.enumerated() where (orderMask & (1 << i)) != 0 {
            orderArr.append(s.rawValue)
            if (orderMask & 1) != 0 { orderArr.append(s.rawValue) }
        }
        if orderMask % 3 == 0 { orderArr.append("unknownFutureSection") }
        for enabledMask in 0..<(1 << allSections.count) {
            var enabledArr: [Any] = []
            for (i, s) in allSections.enumerated() where (enabledMask & (1 << i)) != 0 {
                enabledArr.append(s.rawValue)
                if (enabledMask & 2) != 0 { enabledArr.append(s.rawValue) }
            }
            if enabledMask % 5 == 0 { enabledArr.append("bogusSection") }
            let payload = try JSONSerialization.data(withJSONObject: [
                "sectionOrder": orderArr,
                "enabledSections": enabledArr
            ])
            let cfg = try decoder.decode(StartPageConfig.self, from: payload)
            try ptkAssert(cfg.sectionOrder.count == allSections.count, "StartPageConfig sectionOrder count mismatch")
            try ptkAssert(Set(cfg.sectionOrder) == Set(allSections), "StartPageConfig sectionOrder missing cases")
            try ptkAssert(Set(cfg.enabledSections).isSubset(of: Set(cfg.sectionOrder)), "enabledSections not subset of sectionOrder")
            try ptkAssert(Set(cfg.enabledSections).count == cfg.enabledSections.count, "enabledSections contains duplicates")
            try ptkAssert(cfg.visibleOrderedSections == cfg.sectionOrder.filter { cfg.enabledSections.contains($0) }, "visibleOrderedSections mismatch")
        }
    }

    // 2. ToolbarConfig: {}, [], null, bad types, unknown kinds, duplicate items
    let toolbarPayloads = [
        "{}",
        #"{"items":[]}"#,
        #"{"items":null}"#,
        #"{"items":"invalid"}"#,
        #"{"items":[null,123,{},{"kind":"futureWidget"},{"kind":"bookmarks"},{"kind":"bookmarks"}]}"#,
        #"{"items":[{"kind":"flexibleSpace"},{"kind":"flexibleSpace"},{"kind":"space"},{"kind":"space"}]}"#,
        #"{"items":[{"id":"not-a-uuid","kind":"downloads"}]}"#
    ]
    for raw in toolbarPayloads {
        let cfg = try decoder.decode(ToolbarConfig.self, from: Data(raw.utf8))
        try ptkAssert(cfg.contains(.addressBar), "ToolbarConfig missing .addressBar for \(raw)")
        var seen = Set<ToolbarItemKind>()
        for entry in cfg.items where !entry.kind.allowsMultipleInstances {
            try ptkAssert(seen.insert(entry.kind).inserted, "ToolbarConfig duplicate non-multi kind \(entry.kind)")
        }
    }

    // 3. BrowserSettings: {} + single-key drop/corrupt resilience
    let emptySettings = try decoder.decode(BrowserSettings.self, from: Data("{}".utf8))
    try ptkAssert(inv006SettingsEqualIgnoringToolbarIDs(emptySettings, BrowserSettings()), "BrowserSettings {} != defaults")

    let fullData = try JSONEncoder().encode(BrowserSettings())
    guard let fullDict = try JSONSerialization.jsonObject(with: fullData) as? [String: Any] else {
        try ptkFail("Failed to encode BrowserSettings dictionary")
    }
    for (key, _) in fullDict {
        var dropped = fullDict
        dropped.removeValue(forKey: key)
        if key != "homepageURL" { dropped["homepageURL"] = "https://probe.example" }
        let s1 = try decoder.decode(BrowserSettings.self, from: JSONSerialization.data(withJSONObject: dropped))
        if key != "homepageURL" {
            try ptkAssert(s1.homepageURL == "https://probe.example", "BrowserSettings lost homepageURL when dropping \(key)")
        }

        var corrupted = fullDict
        corrupted[key] = (corrupted[key] is String) ? 99999 : "CORRUPT_TYPE_VALUE"
        if key != "homepageURL" { corrupted["homepageURL"] = "https://probe2.example" }
        let s2 = try decoder.decode(BrowserSettings.self, from: JSONSerialization.data(withJSONObject: corrupted))
        if key != "homepageURL" {
            try ptkAssert(s2.homepageURL == "https://probe2.example", "BrowserSettings lost homepageURL when corrupting \(key)")
        }
    }

    // 4. FastJSON Int boundaries (Int.min, Int.min + 1, -1, 0, Int.max) + PersistenceManager roundtrip + ISO8601 compat
    let intBoundaries = [Int.min, Int.min + 1, -1, 0, 1, Int.max]
    for v in intBoundaries {
        var buf: [UInt8] = [0x5B]
        FastJSON.appendInt(v, to: &buf)
        buf.append(0x5D)
        let decoded = try decoder.decode([Int].self, from: Data(buf))
        try ptkAssert(decoded == [v], "FastJSON.appendInt(\(v)) roundtrip failed: \(String(decoding: buf, as: UTF8.self))")
    }

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inv006_base_\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let pm = PersistenceManager(baseDirectory: dir)
    let fixedDate = Date(timeIntervalSince1970: 1_700_000_123.5)

    let histEntries = intBoundaries.enumerated().map { idx, count in
        HistoryEntry(
            title: "Entry \(idx) \"\\/\n\t中文🚀",
            urlString: "https://example.com/\(idx)",
            visitedAt: fixedDate,
            visitCount: count
        )
    }
    pm.save(histEntries, to: "history.json", synchronous: true)
    let loadedHist = pm.load([HistoryEntry].self, from: "history.json")
    try ptkAssert(loadedHist == histEntries, "HistoryEntry Int boundary FastJSON roundtrip failed")

    for count in intBoundaries {
        let stats = PrivacyStats(
            totalTrackersBlocked: count,
            blockedByDomain: ["tracker.example": count],
            recentRecords: [TrackerBlockRecord(blockedHost: "tracker.example", pageHost: "site.example", timestamp: fixedDate)]
        )
        pm.save(stats, to: "privacy_stats.json", synchronous: true)
        let loadedStats = pm.load(PrivacyStats.self, from: "privacy_stats.json")
        try ptkAssert(loadedStats == stats, "PrivacyStats FastJSON roundtrip failed for count=\(count)")
    }

    // Ring buffer wrap-around (250 blocks > capacity 100)
    var ringStats = PrivacyStats()
    for i in 0..<250 {
        ringStats.recordBlock(host: "t\(i % 11).example", pageHost: "p\(i).example", at: Date(timeIntervalSince1970: Double(1_700_000_000 + i)))
    }
    pm.save(ringStats, to: "privacy_ring.json", synchronous: true)
    let loadedRing = pm.load(PrivacyStats.self, from: "privacy_ring.json")
    try ptkAssert(loadedRing == ringStats, "PrivacyStats ring buffer roundtrip mismatch")
    try ptkAssert(loadedRing?.recentRecords.count == 100, "PrivacyStats recentRecords cap != 100")

    // Baseline 3e8fb53 ISO8601 date compatibility
    let isoJSON = """
    [{"id":"\(UUID().uuidString)","title":"Basic","urlString":"https://apple.com","domain":"apple.com","visitedAt":"2026-01-01T12:34:56Z","visitCount":3},
     {"id":"\(UUID().uuidString)","title":"Frac","urlString":"https://swift.org","domain":"swift.org","visitedAt":"2026-01-01T12:34:56.789Z","visitCount":1},
     {"id":"\(UUID().uuidString)","title":"TZ","urlString":"https://webkit.org","domain":"webkit.org","visitedAt":"2026-01-01T12:34:56+08:00","visitCount":2}]
    """
    try Data(isoJSON.utf8).write(to: pm.fileURL(named: "history_iso.json"), options: .atomic)
    let loadedISO = pm.load([HistoryEntry].self, from: "history_iso.json")
    try ptkAssert(loadedISO?.count == 3, "ISO8601 baseline compatibility failed")
}

private func inv006VerifyRandomizedTrial(prng: inout SplitMix64, decoder: JSONDecoder) throws {
    // 1. Randomized ToolbarConfig fuzzing
    let allKinds = ToolbarItemKind.allCases
    let count = prng.nextInt(in: 0...20)
    var itemsArr: [Any] = []
    for _ in 0..<count {
        switch prng.nextInt(in: 0...8) {
        case 0: itemsArr.append(["kind": "unknown_\(prng.nextInt(in: 0...99))"])
        case 1: itemsArr.append(NSNull())
        case 2: itemsArr.append(["id": "invalid-uuid", "kind": prng.pick(from: allKinds).rawValue])
        default: itemsArr.append(["id": UUID().uuidString, "kind": prng.pick(from: allKinds).rawValue])
        }
    }
    let tbData = try JSONSerialization.data(withJSONObject: ["items": itemsArr, "showIconLabels": prng.nextBool()])
    let tbCfg = try decoder.decode(ToolbarConfig.self, from: tbData)
    try ptkAssert(tbCfg.contains(.addressBar), "ToolbarConfig fuzz missing .addressBar")
    var seen = Set<ToolbarItemKind>()
    for entry in tbCfg.items where !entry.kind.allowsMultipleInstances {
        try ptkAssert(seen.insert(entry.kind).inserted, "ToolbarConfig fuzz duplicate non-multi kind \(entry.kind)")
    }
    let tbRoundtrip = try decoder.decode(ToolbarConfig.self, from: JSONEncoder().encode(tbCfg))
    try ptkAssert(tbRoundtrip == tbCfg, "ToolbarConfig roundtrip failed")

    // 2. Randomized BrowserSettings partial/corrupt subset
    let defaults = BrowserSettings()
    let fullData = try JSONEncoder().encode(defaults)
    guard let fullDict = try JSONSerialization.jsonObject(with: fullData) as? [String: Any] else {
        try ptkFail("Failed to encode BrowserSettings")
    }
    var sub: [String: Any] = [:]
    for (k, v) in fullDict where prng.nextBool(probability: 0.4) {
        if prng.nextBool(probability: 0.2) { sub[k] = NSNull() }
        else if prng.nextBool(probability: 0.15) { sub[k] = ["corrupt": 1] }
        else { sub[k] = v }
    }
    let expectedHomepage = prng.nextURLString()
    sub["homepageURL"] = expectedHomepage
    sub["unknownFutureSetting_\(prng.nextInt(in: 0...99))"] = ["nested": [1, 2]]
    let bs = try decoder.decode(BrowserSettings.self, from: JSONSerialization.data(withJSONObject: sub))
    try ptkAssert(bs.homepageURL == expectedHomepage, "BrowserSettings lost homepageURL under fuzz")
    try ptkAssert(bs.toolbarConfig.contains(.addressBar), "BrowserSettings fuzz toolbarConfig missing .addressBar")

    // 3. Randomized FastJSON HistoryEntry roundtrip including Int extremes
    let edgeCounts = [Int.min, Int.min + 1, -1, 0, 1, Int.max, prng.nextInt(in: -1_000_000...1_000_000)]
    let countVal = prng.pick(from: edgeCounts)
    let entry = HistoryEntry(
        title: prng.nextUnicodeString(minLength: 0, maxLength: 24),
        urlString: prng.nextURLString(),
        visitedAt: Date(timeIntervalSince1970: Double(prng.nextInt(in: 0...2_000_000_000))),
        visitCount: countVal
    )
    let fastBytes = [entry].encodeFastJSONBytes()
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .secondsSince1970
    let rtEntry = try dec.decode([HistoryEntry].self, from: fastBytes)
    try ptkAssert(rtEntry == [entry], "Randomized HistoryEntry FastJSON roundtrip mismatch for count=\(countVal)")
}

private func inv006VerifyConcurrentPersistence() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inv006_conc_\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let pm = PersistenceManager(baseDirectory: dir)

    let group = DispatchGroup()
    let queues = (0..<6).map { DispatchQueue(label: "safarium.inv006.q.\($0)", attributes: .concurrent) }
    for qIdx in 0..<6 {
        group.enter()
        queues[qIdx].async {
            for iter in 0..<40 {
                let cfg = StartPageConfig(
                    sectionOrder: StartPageSectionKind.allCases,
                    enabledSections: [.favorites],
                    backgroundPreset: .tahoeGlass,
                    customBackgroundImagePath: "/tmp/q\(qIdx)-\(iter)",
                    showBackgroundImage: true,
                    useSameConfigAcrossWindows: false
                )
                pm.save(cfg, to: "conc_\(qIdx % 2).json", synchronous: iter % 13 == 0)
                if iter % 9 == 0 {
                    let h = [HistoryEntry(title: "q\(qIdx)-\(iter)", urlString: "https://example.com/\(iter)", visitedAt: Date(timeIntervalSince1970: 1_700_000_000), visitCount: iter == 0 ? Int.min : iter)]
                    pm.save(h, to: "conc_hist_\(qIdx % 2).json", synchronous: iter % 18 == 0)
                    _ = pm.load([HistoryEntry].self, from: "conc_hist_\(qIdx % 2).json")
                }
                if iter % 10 == 0 {
                    _ = pm.load(StartPageConfig.self, from: "conc_\(qIdx % 2).json")
                }
                if iter % 19 == 0 {
                    pm.flushSync()
                }
            }
            group.leave()
        }
    }
    group.wait()

    for slot in 0..<2 {
        pm.save(
            StartPageConfig(customBackgroundImagePath: "/final/\(slot)"),
            to: "conc_\(slot).json",
            synchronous: false
        )
        pm.save(
            [HistoryEntry(title: "final-\(slot)", urlString: "https://example.com/final/\(slot)", visitedAt: Date(timeIntervalSince1970: 1_700_000_000), visitCount: Int.min)],
            to: "conc_hist_\(slot).json",
            synchronous: false
        )
    }
    pm.flushSync()
    try ptkAssert(!pm.hasPendingWrites, "PersistenceManager.hasPendingWrites remained true after flushSync()")
    for slot in 0..<2 {
        let loaded = pm.load(StartPageConfig.self, from: "conc_\(slot).json")
        try ptkAssert(loaded?.customBackgroundImagePath == "/final/\(slot)", "Final flush lost slot \(slot)")
        let loadedHist = pm.load([HistoryEntry].self, from: "conc_hist_\(slot).json")
        try ptkAssert(loadedHist?.first?.visitCount == Int.min, "Final concurrent HistoryEntry flush lost Int.min on slot \(slot)")
    }
}

@MainActor
final class INV_006_Invariant: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantProof(
            invId: "INV-006",
            title: "Atomic JSON Persistence, Serialization Threading & Schema Roundtrip"
        ) { prng, trial in
            let decoder = JSONDecoder()
            if trial == 0 {
                try inv006VerifyExhaustiveBaseline(decoder: decoder)
                try inv006VerifyConcurrentPersistence()
            } else if trial % 50 == 0 {
                try inv006VerifyConcurrentPersistence()
            }
            try inv006VerifyRandomizedTrial(prng: &prng, decoder: decoder)
        }
    }
}
