import Foundation

// MARK: - Private Helpers (Scoped to Shard_INV_003)

private func inv003GenerateInput(_ prng: inout SplitMix64, trial: Int) -> String {
    let wsPad = ["", " ", "  ", "\t", "\n", "\r\n", "\u{00A0}", "\u{3000}"]
    let lead = prng.nextBool(probability: 0.25) ? prng.pick(from: wsPad) : ""
    let tail = prng.nextBool(probability: 0.25) ? prng.pick(from: wsPad) : ""

    let core: String
    switch trial % 11 {
    case 0:
        core = prng.nextURLString(includeSpecialSchemes: true)
    case 1:
        let a = prng.nextInt(in: 1...254)
        let b = prng.nextInt(in: 0...255)
        let c = prng.nextInt(in: 0...255)
        let d = prng.nextBool() ? prng.nextInt(in: 0...9) : prng.nextInt(in: 10...254)
        core = "\(a).\(b).\(c).\(d)"
    case 2:
        let h1 = String(prng.nextInt(in: 0...0xFFFF), radix: 16)
        let h2 = String(prng.nextInt(in: 0...0xFFFF), radix: 16)
        core = "[\(h1):\(h2)::1]"
    case 3:
        let whole = prng.nextInt(in: 0...999)
        let frac = prng.nextInt(in: 10...99)
        core = "\(whole).\(frac)"
    case 4:
        let local = prng.nextASCIIString(minLength: 1, maxLength: 8)
        let dom = prng.nextHostName(includeIPs: false, includeLocal: false)
        core = "mailto:\(local)@\(dom)"
    case 5:
        let payload = prng.nextASCIIString(minLength: 1, maxLength: 12)
        core = prng.pick(from: ["data:text/html,\(payload)", "about:blank", "about:\(payload)", "safarium://start", "SAFARiUM://START"])
    case 6:
        let host = prng.pick(from: ["localhost", "LOCALHOST", "127.0.0.1", "[::1]"])
        let port = prng.nextInt(in: 80...9999)
        core = prng.nextBool() ? "\(host):\(port)/path" : host
    case 7:
        core = prng.nextHostName(includeIPs: false, includeLocal: false)
    case 8:
        let w1 = prng.nextASCIIString(minLength: 1, maxLength: 10)
        let w2 = prng.nextASCIIString(minLength: 1, maxLength: 10)
        core = "\(w1) \(w2)"
    case 9:
        core = prng.pick(from: ["€", "あ", "©", "€100", "あ.jp", "café—latte"])
    default:
        core = prng.nextUnicodeString(minLength: 0, maxLength: 18)
    }

    return lead + core + tail
}

private func inv003VerifyUnicodeTerminationAndParity() throws {
    let cases = ["€", "あ", "©", "\u{00A0}€\u{3000}", "\u{00A0}1.1.1.1\u{3000}", "\u{3000}mailto:user@example.com\u{00A0}"]
    for input in cases {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearch = SafariumURL.isSearchQuery(input)
        try ptkAssert(
            isSearch == SafariumURL.isSearchQuery(trimmed),
            "Unicode trim parity mismatch for \(String(reflecting: input))"
        )
        for engine in SearchEngineKind.allCases {
            let norm = SafariumURL.normalizedURLOrSearch(input, searchEngine: engine)
            let isSearchResult = (norm == engine.searchURL(for: trimmed))
            try ptkAssert(
                isSearch == isSearchResult,
                "Unicode parity mismatch [\(engine.rawValue)] for \(String(reflecting: input)): isSearchQuery=\(isSearch), norm=\(norm)"
            )
        }
    }
}

private func inv003VerifyParity(_ prng: inout SplitMix64, trials: Int) throws {
    for trial in 0..<trials {
        let input = inv003GenerateInput(&prng, trial: trial)
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearch = SafariumURL.isSearchQuery(input)
        let trimmedIsSearch = SafariumURL.isSearchQuery(trimmed)

        try ptkAssert(
            isSearch == trimmedIsSearch,
            "isSearchQuery trim parity mismatch at trial \(trial) for \(String(reflecting: input)): raw=\(isSearch) vs trimmed=\(trimmedIsSearch)"
        )

        for engine in SearchEngineKind.allCases {
            let norm = SafariumURL.normalizedURLOrSearch(input, searchEngine: engine)
            let normTrimmed = SafariumURL.normalizedURLOrSearch(trimmed, searchEngine: engine)
            try ptkAssert(
                norm == normTrimmed,
                "normalizedURLOrSearch trim parity mismatch at trial \(trial) [\(engine.rawValue)] for \(String(reflecting: input))"
            )

            let expectedSearchURL = engine.searchURL(for: trimmed)
            let isSearchResult = (norm == expectedSearchURL)
            try ptkAssert(
                isSearch == isSearchResult,
                "Classification/normalization parity violated at trial \(trial) [\(engine.rawValue)] for \(String(reflecting: input)): isSearchQuery=\(isSearch), norm=\(String(reflecting: norm)), expectedSearch=\(String(reflecting: expectedSearchURL))"
            )
        }
    }
}

private func inv003CollectMisclassificationCounterexamples() throws -> [String] {
    let engine = SearchEngineKind.google
    var witnesses: [String] = []

    // 1. Valid IPv4 with 1-char final octet is misclassified as search query
    let ipv4 = "1.1.1.1"
    let ipv4IsSearch = SafariumURL.isSearchQuery(ipv4)
    let ipv4Norm = SafariumURL.normalizedURLOrSearch(ipv4, searchEngine: engine)
    try ptkAssert(
        ipv4IsSearch && ipv4Norm == engine.searchURL(for: ipv4),
        "Expected HEAD to misclassify '\(ipv4)' as search; got isSearchQuery=\(ipv4IsSearch), norm=\(ipv4Norm)"
    )
    witnesses.append("ipv4(\(ipv4))=>search:\(ipv4Norm)")

    // 2. Arbitrary bracketed IPv6 literal is misclassified as search query
    let ipv6 = "[2001:db8::1]"
    let ipv6IsSearch = SafariumURL.isSearchQuery(ipv6)
    let ipv6Norm = SafariumURL.normalizedURLOrSearch(ipv6, searchEngine: engine)
    try ptkAssert(
        ipv6IsSearch && ipv6Norm == engine.searchURL(for: ipv6),
        "Expected HEAD to misclassify '\(ipv6)' as search; got isSearchQuery=\(ipv6IsSearch), norm=\(ipv6Norm)"
    )
    witnesses.append("ipv6(\(ipv6))=>search:\(ipv6Norm)")

    // 3. Decimal number is misclassified as domainLike ("https://3.14")
    let decimal = "3.14"
    let decimalIsSearch = SafariumURL.isSearchQuery(decimal)
    let decimalNorm = SafariumURL.normalizedURLOrSearch(decimal, searchEngine: engine)
    try ptkAssert(
        !decimalIsSearch && decimalNorm == "https://3.14",
        "Expected HEAD to misclassify '\(decimal)' as domainLike; got isSearchQuery=\(decimalIsSearch), norm=\(decimalNorm)"
    )
    witnesses.append("decimal(\(decimal))=>domain:\(decimalNorm)")

    // 4. Non-slash scheme mailto: is corrupted with "https://"
    let mailto = "mailto:user@example.com"
    let mailtoIsSearch = SafariumURL.isSearchQuery(mailto)
    let mailtoNorm = SafariumURL.normalizedURLOrSearch(mailto, searchEngine: engine)
    try ptkAssert(
        !mailtoIsSearch && mailtoNorm == "https://mailto:user@example.com",
        "Expected HEAD to misclassify '\(mailto)' as domainLike; got isSearchQuery=\(mailtoIsSearch), norm=\(mailtoNorm)"
    )
    witnesses.append("mailto(\(mailto))=>domain:\(mailtoNorm)")

    // 5. Non-slash scheme data: is misclassified as search query
    let dataURL = "data:text/html,hi"
    let dataIsSearch = SafariumURL.isSearchQuery(dataURL)
    let dataNorm = SafariumURL.normalizedURLOrSearch(dataURL, searchEngine: engine)
    try ptkAssert(
        dataIsSearch && dataNorm == engine.searchURL(for: dataURL),
        "Expected HEAD to misclassify '\(dataURL)' as search; got isSearchQuery=\(dataIsSearch), norm=\(dataNorm)"
    )
    witnesses.append("data(\(dataURL))=>search:\(dataNorm)")

    return witnesses
}

// MARK: - Shard Registration

@MainActor
final class Shard_INV_003: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-003",
            title: "URL Normalization vs. Search Query Classification Parity & IP/Scheme Accuracy"
        ) { prng in
            let parityTrials = 500
            try inv003VerifyUnicodeTerminationAndParity()
            try inv003VerifyParity(&prng, trials: parityTrials)
            let witnesses = try inv003CollectMisclassificationCounterexamples()
            return "parity_ok(\(parityTrials)x5_engines+unicode); " + witnesses.joined(separator: "; ")
        }
    }
}
