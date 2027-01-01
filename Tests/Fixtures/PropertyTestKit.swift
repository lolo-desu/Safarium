// PropertyTestKit.swift
// Zero-dependency deterministic property-based testing, shrinking, and invariant
// verification kit for Safarium Swift test shards.

import Foundation
import ObjectiveC.runtime

// MARK: - Deterministic PRNGs (SplitMix64 & XorShift64*)

public struct SplitMix64: Sendable, RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    public mutating func next() -> UInt64 {
        nextUInt64()
    }

    public mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func fork() -> SplitMix64 {
        SplitMix64(seed: nextUInt64() ^ 0xA076_1D64_78BD_642F)
    }

    public mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        precondition(range.lowerBound <= range.upperBound, "Empty range")
        let span = UInt64(bitPattern: Int64(range.upperBound) &- Int64(range.lowerBound))
        if span == UInt64.max {
            return Int(bitPattern: UInt(truncatingIfNeeded: nextUInt64()))
        }
        let bound = span &+ 1
        // Unbiased rejection sampling
        let threshold = (0 &- bound) % bound
        var r: UInt64
        repeat {
            r = nextUInt64()
        } while r < threshold
        let offset = Int64(bitPattern: r % bound)
        return Int(Int64(range.lowerBound) &+ offset)
    }

    public mutating func nextInt(in range: Range<Int>) -> Int {
        precondition(range.lowerBound < range.upperBound, "Empty range")
        return nextInt(in: range.lowerBound...(range.upperBound - 1))
    }

    public mutating func nextDouble(in range: ClosedRange<Double> = 0.0...1.0) -> Double {
        let unit = Double(nextUInt64() >> 11) * (1.0 / Double(UInt64(1) << 53))
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }

    public mutating func nextBool(probability: Double = 0.5) -> Bool {
        if probability <= 0.0 { return false }
        if probability >= 1.0 { return true }
        return nextDouble() < probability
    }

    public mutating func pick<C: Collection>(from collection: C) -> C.Element {
        precondition(!collection.isEmpty, "Cannot pick from empty collection")
        let offset = nextInt(in: 0..<collection.count)
        let idx = collection.index(collection.startIndex, offsetBy: offset)
        return collection[idx]
    }

    public mutating func shuffle<T>(_ array: inout [T]) {
        guard array.count > 1 else { return }
        for i in stride(from: array.count - 1, through: 1, by: -1) {
            let j = nextInt(in: 0...i)
            if i != j { array.swapAt(i, j) }
        }
    }

    public mutating func nextASCIIString(
        minLength: Int = 0,
        maxLength: Int = 24,
        alphabet: String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    ) -> String {
        let chars = Array(alphabet)
        precondition(!chars.isEmpty)
        let len = nextInt(in: minLength...max(minLength, maxLength))
        var out = String()
        out.reserveCapacity(len)
        for _ in 0..<len {
            out.append(pick(from: chars))
        }
        return out
    }

    public mutating func nextUnicodeString(minLength: Int = 0, maxLength: Int = 20) -> String {
        let pool: [Character] = Array("abcXYZ019-_./:?&= 中文测试ßéñ🚀")
        let len = nextInt(in: minLength...max(minLength, maxLength))
        var out = String()
        out.reserveCapacity(len)
        for _ in 0..<len {
            out.append(pick(from: pool))
        }
        return out
    }

    public mutating func nextHostName(includeIPs: Bool = true, includeLocal: Bool = true) -> String {
        if includeLocal && nextBool(probability: 0.12) {
            return pick(from: ["localhost", "127.0.0.1", "[::1]", "printer.local", "nas.local"])
        }
        if includeIPs && nextBool(probability: 0.15) {
            let a = nextInt(in: 1...254)
            let b = nextInt(in: 0...255)
            let c = nextInt(in: 0...255)
            let d = nextInt(in: 1...254)
            return "\(a).\(b).\(c).\(d)"
        }
        let tlds = ["com", "org", "net", "io", "dev", "com.cn", "co.uk", "co.jp"]
        let labels = nextInt(in: 1...3)
        var parts: [String] = []
        for _ in 0..<labels {
            parts.append(nextASCIIString(minLength: 2, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789-").trimmingCharacters(in: CharacterSet(charactersIn: "-")))
        }
        let cleaned = parts.map { $0.isEmpty ? "site" : $0 }
        return (cleaned + [pick(from: tlds)]).joined(separator: ".")
    }

    public mutating func nextURLString(includeSpecialSchemes: Bool = true) -> String {
        if includeSpecialSchemes && nextBool(probability: 0.18) {
            return pick(from: [
                "",
                "   ",
                "about:blank",
                "safarium://start",
                "mailto:user@example.com",
                "data:text/html,<h1>Hi</h1>",
                "http://localhost:8080/test",
                "http://127.0.0.1:3000/api",
                "http://192.168.1.10/admin",
                "https://1.1.1.1/dns-query",
                "https://[2001:db8::1]/",
            ])
        }
        let scheme = nextBool(probability: 0.7) ? "https" : "http"
        let host = nextHostName(includeIPs: true, includeLocal: false)
        let pathLen = nextInt(in: 0...3)
        var path = ""
        for _ in 0..<pathLen {
            path += "/" + nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789_-")
        }
        if nextBool(probability: 0.25) {
            path += "?q=" + nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
        }
        return "\(scheme)://\(host)\(path)"
    }
}

public struct XorShift64Star: Sendable, RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        var sm = SplitMix64(seed: seed)
        let initial = sm.nextUInt64()
        self.state = initial == 0 ? 0x9E37_79B9_7F4A_7C15 : initial
    }

    public mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 0x2545_F491_4F6C_DD1D
    }
}

// MARK: - Shrinking Primitives

public enum Shrink {
    public static func int(_ value: Int) -> [Int] {
        if value == 0 { return [] }
        var candidates: [Int] = [0]
        if value < 0 { candidates.append(-value) }
        var cur = value / 2
        while cur != 0 && abs(cur) < abs(value) {
            candidates.append(cur)
            cur /= 2
        }
        if value > 1 { candidates.append(value - 1) }
        if value < -1 { candidates.append(value + 1) }
        var seen = Set<Int>()
        return candidates.filter { $0 != value && seen.insert($0).inserted }
    }

    public static func double(_ value: Double) -> [Double] {
        if value == 0.0 || !value.isFinite { return [] }
        var out: [Double] = [0.0]
        if value < 0 { out.append(-value) }
        let rounded = value.rounded()
        if rounded != value { out.append(rounded) }
        let half = value / 2.0
        if abs(half) > 1e-9 && half != value { out.append(half) }
        return out
    }

    public static func string(_ s: String) -> [String] {
        if s.isEmpty { return [] }
        var out: [String] = [""]
        let chars = Array(s)
        if chars.count > 1 {
            let mid = chars.count / 2
            out.append(String(chars[..<mid]))
            out.append(String(chars[mid...]))
            // Drop slices
            for i in 0..<min(chars.count, 16) {
                var copy = chars
                copy.remove(at: i)
                out.append(String(copy))
            }
        }
        var seen = Set<String>()
        return out.filter { $0 != s && seen.insert($0).inserted }
    }

    public static func array<T>(_ arr: [T], shrinkElement: ((T) -> [T])? = nil) -> [[T]] {
        if arr.isEmpty { return [] }
        var out: [[T]] = [[]]
        if arr.count > 1 {
            let mid = arr.count / 2
            out.append(Array(arr[..<mid]))
            out.append(Array(arr[mid...]))
            for i in 0..<min(arr.count, 24) {
                var copy = arr
                copy.remove(at: i)
                out.append(copy)
            }
        }
        if let shrinkElement = shrinkElement {
            for i in 0..<min(arr.count, 12) {
                for cand in shrinkElement(arr[i]).prefix(4) {
                    var copy = arr
                    copy[i] = cand
                    out.append(copy)
                }
            }
        }
        return out
    }

    public static func pair<A, B>(
        _ value: (A, B),
        shrinkA: (A) -> [A],
        shrinkB: (B) -> [B]
    ) -> [(A, B)] {
        var out: [(A, B)] = []
        for a in shrinkA(value.0) { out.append((a, value.1)) }
        for b in shrinkB(value.1) { out.append((value.0, b)) }
        return out
    }
}

// MARK: - Core Assertions, Results & `forAll`

public struct PropertyFailure: Error, CustomStringConvertible, Sendable {
    public let message: String
    public init(_ message: String) {
        self.message = message
    }
    public var description: String { message }
}

public func ptkAssert(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "Assertion failed") throws {
    if !condition() {
        throw PropertyFailure(message())
    }
}

public func ptkFail(_ message: String) throws -> Never {
    throw PropertyFailure(message)
}

public enum TestMode: String, Codable, Sendable {
    case head
    case prefix
    case invariants
}

public enum TestStatus: String, Codable, Sendable {
    case pass = "PASS"
    case fail = "FAIL"
    case proven = "PROVEN"
    case counterexampleVerified = "COUNTEREXAMPLE_VERIFIED"
    case skip = "SKIP"
}

public enum InvariantKind: String, Codable, Sendable {
    case proof
    case counterexample
}

public struct PropertyTestConfig: Sendable {
    public var seed: UInt64
    public var trials: Int
    public var mode: TestMode
    public var filter: String?
    public var jsonOutput: Bool
    public var jsonOutPath: String?
    public var listOnly: Bool

    public init(
        seed: UInt64 = 0x5AFA_1210_2026_0001,
        trials: Int = 100,
        mode: TestMode = .head,
        filter: String? = nil,
        jsonOutput: Bool = false,
        jsonOutPath: String? = nil,
        listOnly: Bool = false
    ) {
        self.seed = seed
        self.trials = max(1, trials)
        self.mode = mode
        self.filter = filter
        self.jsonOutput = jsonOutput
        self.jsonOutPath = jsonOutPath
        self.listOnly = listOnly
    }
}

public struct PropertyResult: Codable, Sendable {
    public let id: String
    public let bugId: String?
    public let propId: String?
    public let invId: String?
    public let title: String
    public let mode: String
    public let status: TestStatus
    public let trialsRun: Int
    public let seed: String
    public let shrinkSteps: Int
    public let counterexample: String?
    public let message: String
    public let elapsedMs: Double
    public let commit: String?
    public let language: String

    enum CodingKeys: String, CodingKey {
        case id
        case bugId = "bug_id"
        case propId = "prop_id"
        case invId = "inv_id"
        case title
        case mode
        case status
        case trialsRun = "trials_run"
        case seed
        case shrinkSteps = "shrink_steps"
        case counterexample
        case message
        case elapsedMs = "elapsed_ms"
        case commit
        case language
    }

    public func formattedLine() -> String {
        let label: String
        if let bugId = bugId {
            label = propId.map { "\($0)(\(bugId))" } ?? bugId
        } else if let invId = invId {
            label = invId
        } else {
            label = id
        }
        var parts = ["\(label): \(status.rawValue)", "[\(mode), trials=\(trialsRun), seed=\(seed)"]
        if shrinkSteps > 0 {
            parts.append(", shrinks=\(shrinkSteps)")
        }
        parts.append(String(format: ", %.2fms]", elapsedMs))
        if let ce = counterexample, !ce.isEmpty {
            parts.append(" counterexample=\(ce)")
        }
        if !message.isEmpty && status != .pass && status != .proven {
            parts.append(" -- \(message)")
        }
        return parts.joined()
    }
}

public struct ForAllOutcome: Sendable {
    public let passed: Bool
    public let trialsRun: Int
    public let shrinkSteps: Int
    public let counterexample: String?
    public let message: String
}

@MainActor
public func forAll<T>(
    trials: Int = 100,
    seed: UInt64 = 0x5AFA_1210_2026_0001,
    maxShrinkSteps: Int = 200,
    generate: (inout SplitMix64, Int) -> T,
    shrink: ((T) -> [T])? = nil,
    describe: (T) -> String = { String(describing: $0) },
    property: (T) throws -> Void
) -> ForAllOutcome {
    var prng = SplitMix64(seed: seed)
    let count = max(1, trials)

    for trial in 0..<count {
        let sample = generate(&prng, trial)
        do {
            try property(sample)
        } catch {
            var current = sample
            var lastMessage = "\(error)"
            var shrinkSteps = 0

            if let shrinkFn = shrink {
                var improved = true
                while improved && shrinkSteps < maxShrinkSteps {
                    improved = false
                    for candidate in shrinkFn(current) {
                        if shrinkSteps >= maxShrinkSteps { break }
                        do {
                            try property(candidate)
                        } catch let candErr {
                            current = candidate
                            lastMessage = "\(candErr)"
                            shrinkSteps += 1
                            improved = true
                            break
                        }
                    }
                }
            }

            return ForAllOutcome(
                passed: false,
                trialsRun: trial + 1,
                shrinkSteps: shrinkSteps,
                counterexample: describe(current),
                message: lastMessage
            )
        }
    }

    return ForAllOutcome(
        passed: true,
        trialsRun: count,
        shrinkSteps: 0,
        counterexample: nil,
        message: "ok"
    )
}

// MARK: - Registry & Auto-Discovery

public struct PropertyEntry {
    public let bugId: String
    public let propId: String
    public let title: String
    public let commit: String
    public let defaultTrials: Int?
    public let headCheck: @MainActor (PropertyTestConfig) -> PropertyResult
    public let prefixCheck: (@MainActor (PropertyTestConfig) -> PropertyResult)?
}

public struct InvariantEntry {
    public let invId: String
    public let title: String
    public let kind: InvariantKind
    public let check: @MainActor (PropertyTestConfig) -> PropertyResult
}

@MainActor
public final class PropertyTestRegistry {
    public static let shared = PropertyTestRegistry()

    public private(set) var properties: [PropertyEntry] = []
    public private(set) var invariants: [InvariantEntry] = []
    private var discoveredObjCShards = false

    private init() {}

    private static func seedHex(_ seed: UInt64) -> String {
        String(format: "0x%016llx", seed)
    }

    private static func deriveSeed(base: UInt64, tag: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325 ^ base
        for byte in tag.utf8 {
            h ^= UInt64(byte)
            h &*= 0x1000_0000_1B3
        }
        return h
    }

    public func register(
        bugId: String,
        propId: String = "",
        title: String,
        commit: String = "",
        trials: Int? = nil,
        head: @escaping @MainActor (inout SplitMix64, Int) throws -> Void,
        prefix: (@MainActor (inout SplitMix64, Int) throws -> Void)? = nil
    ) {
        let pid = propId.isEmpty ? Self.defaultPropId(from: bugId) : propId
        let headClosure: @MainActor (PropertyTestConfig) -> PropertyResult = { cfg in
            let n = trials ?? cfg.trials
            let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(bugId):head")
            var prng = SplitMix64(seed: effSeed)
            let start = DispatchTime.now().uptimeNanoseconds
            for t in 0..<n {
                do {
                    try head(&prng, t)
                } catch {
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                    return PropertyResult(
                        id: bugId,
                        bugId: bugId,
                        propId: pid,
                        invId: nil,
                        title: title,
                        mode: "head",
                        status: .fail,
                        trialsRun: t + 1,
                        seed: Self.seedHex(effSeed),
                        shrinkSteps: 0,
                        counterexample: "trial=\(t)",
                        message: "\(error)",
                        elapsedMs: ms,
                        commit: commit.isEmpty ? nil : commit,
                        language: "swift"
                    )
                }
            }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            return PropertyResult(
                id: bugId,
                bugId: bugId,
                propId: pid,
                invId: nil,
                title: title,
                mode: "head",
                status: .pass,
                trialsRun: n,
                seed: Self.seedHex(effSeed),
                shrinkSteps: 0,
                counterexample: nil,
                message: "ok",
                elapsedMs: ms,
                commit: commit.isEmpty ? nil : commit,
                language: "swift"
            )
        }

        let prefixClosure: (@MainActor (PropertyTestConfig) -> PropertyResult)? = prefix.map { prefixFn in
            { cfg in
                let n = trials ?? cfg.trials
                let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(bugId):prefix")
                var prng = SplitMix64(seed: effSeed)
                let start = DispatchTime.now().uptimeNanoseconds
                for t in 0..<n {
                    do {
                        try prefixFn(&prng, t)
                    } catch {
                        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                        return PropertyResult(
                            id: bugId,
                            bugId: bugId,
                            propId: pid,
                            invId: nil,
                            title: title,
                            mode: "prefix",
                            status: .fail,
                            trialsRun: t + 1,
                            seed: Self.seedHex(effSeed),
                            shrinkSteps: 0,
                            counterexample: "trial=\(t)",
                            message: "\(error)",
                            elapsedMs: ms,
                            commit: commit.isEmpty ? nil : commit,
                            language: "swift"
                        )
                    }
                }
                let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                return PropertyResult(
                    id: bugId,
                    bugId: bugId,
                    propId: pid,
                    invId: nil,
                    title: title,
                    mode: "prefix",
                    status: .pass,
                    trialsRun: n,
                    seed: Self.seedHex(effSeed),
                    shrinkSteps: 0,
                    counterexample: nil,
                    message: "pre-fix logic unexpectedly passed",
                    elapsedMs: ms,
                    commit: commit.isEmpty ? nil : commit,
                    language: "swift"
                )
            }
        }

        properties.append(PropertyEntry(
            bugId: bugId,
            propId: pid,
            title: title,
            commit: commit,
            defaultTrials: trials,
            headCheck: headClosure,
            prefixCheck: prefixClosure
        ))
    }

    public func registerForAll<T>(
        bugId: String,
        propId: String = "",
        title: String,
        commit: String = "",
        trials: Int? = nil,
        generate: @escaping @MainActor (inout SplitMix64, Int) -> T,
        shrink: (@MainActor (T) -> [T])? = nil,
        describe: @escaping (T) -> String = { String(describing: $0) },
        head: @escaping @MainActor (T) throws -> Void,
        prefix: (@MainActor (T) throws -> Void)? = nil
    ) {
        let pid = propId.isEmpty ? Self.defaultPropId(from: bugId) : propId
        let headClosure: @MainActor (PropertyTestConfig) -> PropertyResult = { cfg in
            let n = trials ?? cfg.trials
            let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(bugId):head")
            let start = DispatchTime.now().uptimeNanoseconds
            let outcome = forAll(
                trials: n,
                seed: effSeed,
                generate: generate,
                shrink: shrink,
                describe: describe,
                property: head
            )
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            return PropertyResult(
                id: bugId,
                bugId: bugId,
                propId: pid,
                invId: nil,
                title: title,
                mode: "head",
                status: outcome.passed ? .pass : .fail,
                trialsRun: outcome.trialsRun,
                seed: Self.seedHex(effSeed),
                shrinkSteps: outcome.shrinkSteps,
                counterexample: outcome.counterexample,
                message: outcome.message,
                elapsedMs: ms,
                commit: commit.isEmpty ? nil : commit,
                language: "swift"
            )
        }

        let prefixClosure: (@MainActor (PropertyTestConfig) -> PropertyResult)? = prefix.map { prefixFn in
            { cfg in
                let n = trials ?? cfg.trials
                let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(bugId):prefix")
                let start = DispatchTime.now().uptimeNanoseconds
                let outcome = forAll(
                    trials: n,
                    seed: effSeed,
                    generate: generate,
                    shrink: shrink,
                    describe: describe,
                    property: prefixFn
                )
                let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                return PropertyResult(
                    id: bugId,
                    bugId: bugId,
                    propId: pid,
                    invId: nil,
                    title: title,
                    mode: "prefix",
                    status: outcome.passed ? .pass : .fail,
                    trialsRun: outcome.trialsRun,
                    seed: Self.seedHex(effSeed),
                    shrinkSteps: outcome.shrinkSteps,
                    counterexample: outcome.counterexample,
                    message: outcome.passed ? "pre-fix logic unexpectedly passed" : outcome.message,
                    elapsedMs: ms,
                    commit: commit.isEmpty ? nil : commit,
                    language: "swift"
                )
            }
        }

        properties.append(PropertyEntry(
            bugId: bugId,
            propId: pid,
            title: title,
            commit: commit,
            defaultTrials: trials,
            headCheck: headClosure,
            prefixCheck: prefixClosure
        ))
    }

    public func registerRaw(
        bugId: String,
        propId: String = "",
        title: String,
        commit: String = "",
        head: @escaping @MainActor (PropertyTestConfig) -> PropertyResult,
        prefix: (@MainActor (PropertyTestConfig) -> PropertyResult)? = nil
    ) {
        let pid = propId.isEmpty ? Self.defaultPropId(from: bugId) : propId
        properties.append(PropertyEntry(
            bugId: bugId,
            propId: pid,
            title: title,
            commit: commit,
            defaultTrials: nil,
            headCheck: head,
            prefixCheck: prefix
        ))
    }

    public func registerInvariantProof(
        invId: String,
        title: String,
        trials: Int? = nil,
        verify: @escaping @MainActor (inout SplitMix64, Int) throws -> Void
    ) {
        let closure: @MainActor (PropertyTestConfig) -> PropertyResult = { cfg in
            let n = trials ?? cfg.trials
            let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(invId):proof")
            var prng = SplitMix64(seed: effSeed)
            let start = DispatchTime.now().uptimeNanoseconds
            for t in 0..<n {
                do {
                    try verify(&prng, t)
                } catch {
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                    return PropertyResult(
                        id: invId,
                        bugId: nil,
                        propId: nil,
                        invId: invId,
                        title: title,
                        mode: "proof",
                        status: .fail,
                        trialsRun: t + 1,
                        seed: Self.seedHex(effSeed),
                        shrinkSteps: 0,
                        counterexample: "trial=\(t)",
                        message: "\(error)",
                        elapsedMs: ms,
                        commit: nil,
                        language: "swift"
                    )
                }
            }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            return PropertyResult(
                id: invId,
                bugId: nil,
                propId: nil,
                invId: invId,
                title: title,
                mode: "proof",
                status: .proven,
                trialsRun: n,
                seed: Self.seedHex(effSeed),
                shrinkSteps: 0,
                counterexample: nil,
                message: "proven",
                elapsedMs: ms,
                commit: nil,
                language: "swift"
            )
        }
        invariants.append(InvariantEntry(invId: invId, title: title, kind: .proof, check: closure))
    }

    public func registerInvariantCounterexample(
        invId: String,
        title: String,
        verify: @escaping @MainActor (inout SplitMix64) throws -> String
    ) {
        let closure: @MainActor (PropertyTestConfig) -> PropertyResult = { cfg in
            let effSeed = Self.deriveSeed(base: cfg.seed, tag: "\(invId):counterexample")
            var prng = SplitMix64(seed: effSeed)
            let start = DispatchTime.now().uptimeNanoseconds
            do {
                let ce = try verify(&prng)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                if ce.isEmpty {
                    return PropertyResult(
                        id: invId,
                        bugId: nil,
                        propId: nil,
                        invId: invId,
                        title: title,
                        mode: "counterexample",
                        status: .fail,
                        trialsRun: 1,
                        seed: Self.seedHex(effSeed),
                        shrinkSteps: 0,
                        counterexample: nil,
                        message: "counterexample verifier returned empty witness",
                        elapsedMs: ms,
                        commit: nil,
                        language: "swift"
                    )
                }
                return PropertyResult(
                    id: invId,
                    bugId: nil,
                    propId: nil,
                    invId: invId,
                    title: title,
                    mode: "counterexample",
                    status: .counterexampleVerified,
                    trialsRun: 1,
                    seed: Self.seedHex(effSeed),
                    shrinkSteps: 0,
                    counterexample: ce,
                    message: "counterexample verified",
                    elapsedMs: ms,
                    commit: nil,
                    language: "swift"
                )
            } catch {
                let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                return PropertyResult(
                    id: invId,
                    bugId: nil,
                    propId: nil,
                    invId: invId,
                    title: title,
                    mode: "counterexample",
                    status: .fail,
                    trialsRun: 1,
                    seed: Self.seedHex(effSeed),
                    shrinkSteps: 0,
                    counterexample: nil,
                    message: "failed to reproduce counterexample: \(error)",
                    elapsedMs: ms,
                    commit: nil,
                    language: "swift"
                )
            }
        }
        invariants.append(InvariantEntry(invId: invId, title: title, kind: .counterexample, check: closure))
    }

    public func discoverObjCShardsIfNeeded() {
        guard !discoveredObjCShards else { return }
        discoveredObjCShards = true

        guard let imageName = class_getImageName(PropertyTestShard.self) else { return }
        var count: UInt32 = 0
        guard let names = objc_copyClassNamesForImage(imageName, &count) else { return }
        defer { free(UnsafeMutableRawPointer(names)) }

        let propBaseName = String(cString: class_getName(PropertyTestShard.self))
        let invBaseName = String(cString: class_getName(InvariantShard.self))

        var discoveredNames: [String] = []
        discoveredNames.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            discoveredNames.append(String(cString: names[i]))
        }
        discoveredNames.sort()

        for name in discoveredNames {
            if name == propBaseName || name == invBaseName { continue }
            guard let cls: AnyClass = name.withCString({ objc_lookUpClass($0) }) else { continue }
            var sup: AnyClass? = class_getSuperclass(cls)
            while let s = sup {
                let sName = String(cString: class_getName(s))
                if sName == propBaseName {
                    if let shardType = cls as? PropertyTestShard.Type {
                        shardType.register(into: self)
                    }
                    break
                } else if sName == invBaseName {
                    if let shardType = cls as? InvariantShard.Type {
                        shardType.register(into: self)
                    }
                    break
                }
                sup = class_getSuperclass(s)
            }
        }
    }

    private static func defaultPropId(from bugId: String) -> String {
        if bugId.hasPrefix("BUG-") {
            return "P" + bugId.dropFirst(4)
        }
        return bugId
    }
}

// MARK: - Auto-Discovered Shard Base Classes

@MainActor
open class PropertyTestShard: NSObject {
    public required override init() { super.init() }
    open class func register(into registry: PropertyTestRegistry) {}
}

@MainActor
open class InvariantShard: NSObject {
    public required override init() { super.init() }
    open class func register(into registry: PropertyTestRegistry) {}
}

// MARK: - CLI Driver

@MainActor
public enum PropertyTestCLI {
    public static func parseArgs(_ args: [String]) -> PropertyTestConfig {
        var cfg = PropertyTestConfig()
        var i = 1
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--seed":
                if i + 1 < args.count {
                    i += 1
                    let raw = args[i]
                    if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
                        cfg.seed = UInt64(raw.dropFirst(2), radix: 16) ?? cfg.seed
                    } else {
                        cfg.seed = UInt64(raw) ?? cfg.seed
                    }
                }
            case "--trials":
                if i + 1 < args.count {
                    i += 1
                    cfg.trials = max(1, Int(args[i]) ?? cfg.trials)
                }
            case "--mode":
                if i + 1 < args.count {
                    i += 1
                    cfg.mode = TestMode(rawValue: args[i]) ?? cfg.mode
                }
            case "--filter":
                if i + 1 < args.count {
                    i += 1
                    cfg.filter = args[i]
                }
            case "--json":
                cfg.jsonOutput = true
            case "--json-out":
                if i + 1 < args.count {
                    i += 1
                    cfg.jsonOutPath = args[i]
                }
            case "--list":
                cfg.listOnly = true
            default:
                break
            }
            i += 1
        }
        return cfg
    }

    @discardableResult
    public static func runMain(args: [String] = CommandLine.arguments) -> Int32 {
        let cfg = parseArgs(args)
        let reg = PropertyTestRegistry.shared
        reg.discoverObjCShardsIfNeeded()

        let filterTokens: [String] = (cfg.filter ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let matchesFilter: (String, String, String) -> Bool = { id, alt, title in
            guard !filterTokens.isEmpty else { return true }
            return filterTokens.contains { tok in
                id.localizedCaseInsensitiveContains(tok)
                    || alt.localizedCaseInsensitiveContains(tok)
                    || title.localizedCaseInsensitiveContains(tok)
            }
        }

        if cfg.listOnly {
            for p in reg.properties where matchesFilter(p.bugId, p.propId, p.title) {
                print("PROP \(p.bugId) \(p.propId) prefix=\(p.prefixCheck != nil) -- \(p.title)")
            }
            for inv in reg.invariants where matchesFilter(inv.invId, inv.kind.rawValue, inv.title) {
                print("INV \(inv.invId) \(inv.kind.rawValue) -- \(inv.title)")
            }
            return 0
        }

        var results: [PropertyResult] = []
        var exitCode: Int32 = 0

        switch cfg.mode {
        case .head:
            for entry in reg.properties where matchesFilter(entry.bugId, entry.propId, entry.title) {
                let res = entry.headCheck(cfg)
                results.append(res)
                if res.status == .fail { exitCode = 1 }
            }
        case .prefix:
            for entry in reg.properties where matchesFilter(entry.bugId, entry.propId, entry.title) {
                if let prefixFn = entry.prefixCheck {
                    let res = prefixFn(cfg)
                    results.append(res)
                    // In prefix mode, PASS means pre-fix check failed to catch the bug!
                    if res.status != .fail { exitCode = 1 }
                }
            }
        case .invariants:
            for entry in reg.invariants where matchesFilter(entry.invId, entry.kind.rawValue, entry.title) {
                let res = entry.check(cfg)
                results.append(res)
                switch entry.kind {
                case .proof:
                    if res.status != .proven && res.status != .pass { exitCode = 1 }
                case .counterexample:
                    if res.status != .counterexampleVerified { exitCode = 1 }
                }
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        if let outPath = cfg.jsonOutPath, let data = try? encoder.encode(results) {
            try? data.write(to: URL(fileURLWithPath: outPath), options: .atomic)
        }

        if cfg.jsonOutput {
            if let data = try? encoder.encode(results), let text = String(data: data, encoding: .utf8) {
                print(text)
            } else {
                print("[]")
            }
        } else {
            for r in results {
                print(r.formattedLine())
            }
        }

        return exitCode
    }
}
