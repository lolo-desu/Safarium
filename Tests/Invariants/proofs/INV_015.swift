import AppKit
import Foundation

// MARK: - Private Helpers for INV-015

private let inv015Tolerance: CGFloat = 1e-6

private struct CompactTabCase_INV015 {
    let availableSpan: CGFloat
    let estimatedWindowWidth: CGFloat
    let tabCount: Int
    let pinnedCount: Int
    let activeIsPinned: Bool
    let isFocused: Bool
}

@MainActor
private func verifyCompactTabCase_INV015(_ c: CompactTabCase_INV015, context: String) throws {
    let layout = CompactTabWidthMath.compute(
        availableSpan: c.availableSpan,
        estimatedWindowWidth: c.estimatedWindowWidth,
        tabCount: c.tabCount,
        pinnedCount: c.pinnedCount,
        activeIsPinned: c.activeIsPinned,
        isFocused: c.isFocused
    )

    let avail = max(0, c.availableSpan)
    let n = max(0, c.tabCount)
    let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset
    let pinnedW = SafariMetrics.TabBar.pinnedTabWidth
    let minReg: CGFloat = 44

    if n == 0 {
        try ptkAssert(layout.trackWidth == 0, "\(context): n=0 trackWidth must be 0, got \(layout.trackWidth)")
        try ptkAssert(layout.innerWidth == 0, "\(context): n=0 innerWidth must be 0, got \(layout.innerWidth)")
        try ptkAssert(!layout.needsScroll, "\(context): n=0 needsScroll must be false")
        try ptkAssert(layout.activeAddressWidth == 0, "\(context): n=0 activeAddressWidth must be 0")
        try ptkAssert(layout.inactiveRegularWidth == 0, "\(context): n=0 inactiveRegularWidth must be 0")
        try ptkAssert(!layout.isInactiveIconOnly, "\(context): n=0 isInactiveIconOnly must be false")
        try ptkAssert(layout.dividerCount == 0, "\(context): n=0 dividerCount must be 0")
        return
    }

    let pinned = max(0, min(c.pinnedCount, n))
    let unpinned = n - pinned
    let effActivePinned = c.activeIsPinned && pinned > 0
    let inactiveCount = max(0, unpinned - (effActivePinned ? 0 : 1))
    let pinnedTotal = CGFloat(pinned) * pinnedW
    let expectedDividers = (effActivePinned && unpinned > 0) ? max(0, n - 2) : max(0, n - 1)
    let dividerTotal = CGFloat(expectedDividers)

    // 1. Track & inner width containment
    try ptkAssert(
        layout.trackWidth >= 0 && layout.trackWidth <= avail + inv015Tolerance,
        "\(context): trackWidth=\(layout.trackWidth) exceeds availableSpan=\(avail)"
    )
    let expectedInner = max(0, layout.trackWidth - edgePad * 2)
    try ptkAssert(
        abs(layout.innerWidth - expectedInner) <= inv015Tolerance,
        "\(context): innerWidth=\(layout.innerWidth) != expected \(expectedInner)"
    )
    try ptkAssert(
        layout.dividerCount == expectedDividers,
        "\(context): dividerCount=\(layout.dividerCount) != expected \(expectedDividers)"
    )

    let usable = max(0, layout.innerWidth - pinnedTotal - dividerTotal)
    let scrollThreshold = pinnedTotal + min(220, max(160, usable * 0.28)) + CGFloat(inactiveCount) * minReg + dividerTotal

    if layout.needsScroll {
        // 2. Scroll branch invariants
        try ptkAssert(layout.innerWidth > 0, "\(context): needsScroll=true requires innerWidth > 0")
        try ptkAssert(
            scrollThreshold > layout.innerWidth + 1e-12 || scrollThreshold > layout.innerWidth,
            "\(context): needsScroll=true without exceeding threshold"
        )
        let maxActive: CGFloat = c.isFocused ? 340 : 240
        try ptkAssert(
            layout.activeAddressWidth >= 180 - inv015Tolerance && layout.activeAddressWidth <= maxActive + inv015Tolerance,
            "\(context): scrolled activeAddressWidth=\(layout.activeAddressWidth) outside [180, \(maxActive)]"
        )
        try ptkAssert(
            layout.inactiveRegularWidth == 52,
            "\(context): scrolled inactiveRegularWidth=\(layout.inactiveRegularWidth) != 52"
        )
        try ptkAssert(layout.isInactiveIconOnly, "\(context): scrolled isInactiveIconOnly must be true")
    } else if layout.innerWidth == 0 {
        // 3. Zero-inner-width boundary (availableSpan <= 2 * compactTrackEdgeInset)
        try ptkAssert(avail <= edgePad * 2 + inv015Tolerance, "\(context): innerWidth=0 with avail=\(avail) > 6")
        try ptkAssert(layout.activeAddressWidth == 0, "\(context): innerWidth=0 activeAddressWidth must be 0")
        try ptkAssert(layout.inactiveRegularWidth == 0, "\(context): innerWidth=0 inactiveRegularWidth must be 0")
        try ptkAssert(layout.isInactiveIconOnly, "\(context): innerWidth=0 isInactiveIconOnly must be true")
    } else {
        // 4. Non-scroll distribution: zero overflow & exact sum conservation
        try ptkAssert(usable > 0, "\(context): non-scroll innerWidth > 0 must have usable > 0")
        try ptkAssert(
            scrollThreshold <= layout.innerWidth + inv015Tolerance,
            "\(context): !needsScroll yet scrollThreshold=\(scrollThreshold) > innerWidth=\(layout.innerWidth)"
        )
        try ptkAssert(
            layout.activeAddressWidth >= 140 - inv015Tolerance,
            "\(context): non-scroll activeAddressWidth=\(layout.activeAddressWidth) < 140"
        )

        if inactiveCount == 0 {
            try ptkAssert(
                abs(layout.activeAddressWidth - usable) <= inv015Tolerance,
                "\(context): inactiveCount=0 activeAddressWidth=\(layout.activeAddressWidth) != usable=\(usable)"
            )
            try ptkAssert(
                layout.inactiveRegularWidth == 0,
                "\(context): inactiveCount=0 inactiveRegularWidth=\(layout.inactiveRegularWidth) != 0"
            )
            try ptkAssert(!layout.isInactiveIconOnly, "\(context): inactiveCount=0 isInactiveIconOnly must be false")
        } else {
            try ptkAssert(
                layout.inactiveRegularWidth >= minReg - inv015Tolerance,
                "\(context): inactiveRegularWidth=\(layout.inactiveRegularWidth) < \(minReg)"
            )
            try ptkAssert(
                layout.isInactiveIconOnly == (layout.inactiveRegularWidth < 60),
                "\(context): isInactiveIconOnly mismatch for inactiveRegularWidth=\(layout.inactiveRegularWidth)"
            )
        }

        // Exact width conservation matching SafariCompactTabStripView.compactTabRow
        let resolvedActiveW = layout.activeAddressWidth > 0 ? max(140, layout.activeAddressWidth) : 0
        try ptkAssert(
            abs(resolvedActiveW - layout.activeAddressWidth) <= inv015Tolerance,
            "\(context): compactTabRow max(140, activeAddressWidth) inflated \(layout.activeAddressWidth) to \(resolvedActiveW)"
        )

        let renderedInner = pinnedTotal
            + resolvedActiveW
            + CGFloat(inactiveCount) * layout.inactiveRegularWidth
            + dividerTotal
        try ptkAssert(
            abs(renderedInner - layout.innerWidth) <= inv015Tolerance,
            "\(context): sum-conservation violation renderedInner=\(renderedInner) != innerWidth=\(layout.innerWidth)"
        )
        let renderedTrack = renderedInner + edgePad * 2
        try ptkAssert(
            abs(renderedTrack - layout.trackWidth) <= inv015Tolerance,
            "\(context): track sum mismatch renderedTrack=\(renderedTrack) != trackWidth=\(layout.trackWidth)"
        )
        try ptkAssert(
            renderedTrack <= avail + inv015Tolerance,
            "\(context): horizontal overflow renderedTrack=\(renderedTrack) > avail=\(avail)"
        )
    }
}

@MainActor
private func verifyFocusPair_INV015(
    availableSpan: CGFloat,
    estimatedWindowWidth: CGFloat,
    tabCount: Int,
    pinnedCount: Int,
    activeIsPinned: Bool,
    context: String
) throws {
    let unfocused = CompactTabWidthMath.compute(
        availableSpan: availableSpan,
        estimatedWindowWidth: estimatedWindowWidth,
        tabCount: tabCount,
        pinnedCount: pinnedCount,
        activeIsPinned: activeIsPinned,
        isFocused: false
    )
    let focused = CompactTabWidthMath.compute(
        availableSpan: availableSpan,
        estimatedWindowWidth: estimatedWindowWidth,
        tabCount: tabCount,
        pinnedCount: pinnedCount,
        activeIsPinned: activeIsPinned,
        isFocused: true
    )

    try verifyCompactTabCase_INV015(
        CompactTabCase_INV015(
            availableSpan: availableSpan,
            estimatedWindowWidth: estimatedWindowWidth,
            tabCount: tabCount,
            pinnedCount: pinnedCount,
            activeIsPinned: activeIsPinned,
            isFocused: false
        ),
        context: "\(context) unfocused"
    )
    try verifyCompactTabCase_INV015(
        CompactTabCase_INV015(
            availableSpan: availableSpan,
            estimatedWindowWidth: estimatedWindowWidth,
            tabCount: tabCount,
            pinnedCount: pinnedCount,
            activeIsPinned: activeIsPinned,
            isFocused: true
        ),
        context: "\(context) focused"
    )

    try ptkAssert(
        abs(focused.trackWidth - unfocused.trackWidth) <= inv015Tolerance,
        "\(context): trackWidth changed on focus (\(unfocused.trackWidth) -> \(focused.trackWidth))"
    )
    try ptkAssert(
        focused.needsScroll == unfocused.needsScroll,
        "\(context): needsScroll changed on focus"
    )
    try ptkAssert(
        focused.activeAddressWidth >= unfocused.activeAddressWidth - inv015Tolerance,
        "\(context): focus shrank activeAddressWidth (\(unfocused.activeAddressWidth) -> \(focused.activeAddressWidth))"
    )
    if !unfocused.needsScroll && unfocused.innerWidth > 0 && unfocused.activeAddressWidth >= 340 {
        try ptkAssert(
            abs(focused.activeAddressWidth - unfocused.activeAddressWidth) <= inv015Tolerance,
            "\(context): unfocused >= 340 should have zero focus jump (\(unfocused.activeAddressWidth) -> \(focused.activeAddressWidth))"
        )
    }
}

@MainActor
private func runDenseGridSweep_INV015() throws {
    let availableSpans: [CGFloat] = [
        -10, 0, 1, 5, 6, 7, 40, 100, 159, 160, 199, 204, 210, 237, 243, 248, 250,
        280, 300, 320, 360, 400, 450, 500, 570, 580, 605, 620, 680, 760, 860,
        980, 1100, 1400, 2200
    ]
    let windowWidths: [CGFloat] = [0, 320, 640, 1000, 1250, 1280, 1600, 2000, 2560]
    let tabCounts = [0, 1, 2, 3, 4, 5, 8, 12]

    for n in tabCounts {
        let pinnedCandidates: [Int] = n == 0 ? [0] : Array(0...n) + [-1, n + 1]
        for pinned in pinnedCandidates {
            let clampedPinned = max(0, min(pinned, n))
            let activeFlags: [Bool] = clampedPinned == 0 ? [false, true] : [false, true]
            for activeIsPinned in activeFlags {
                for winW in windowWidths {
                    for avail in availableSpans {
                        try verifyFocusPair_INV015(
                            availableSpan: avail,
                            estimatedWindowWidth: winW,
                            tabCount: n,
                            pinnedCount: pinned,
                            activeIsPinned: activeIsPinned,
                            context: "grid(n=\(n),p=\(pinned),ap=\(activeIsPinned),w=\(winW),a=\(avail))"
                        )
                    }
                }
            }
        }
    }

    // Targeted boundary sweep for unpinnedCount == 2 at narrow usableWidth,
    // unpinnedCount == 0 (all pinned), and activeIsPinned == true.
    let edgeConfigs: [(n: Int, pinned: Int, activeIsPinned: Bool)] = [
        (2, 0, false), // unpinned == 2, slots == 2
        (4, 2, false), // unpinned == 2 with pinned prefix, slots == 2
        (3, 1, true),  // unpinned == 2 with activeIsPinned == true, slots == 3
        (2, 2, true),  // unpinned == 0 (all pinned)
        (5, 5, true),  // unpinned == 0 (5 pinned)
        (3, 2, true)   // unpinned == 1 with activeIsPinned == true, slots == 2
    ]
    for cfg in edgeConfigs {
        let baseChrome = CGFloat(cfg.pinned) * SafariMetrics.TabBar.pinnedTabWidth
            + CGFloat((cfg.activeIsPinned && cfg.pinned > 0 && (cfg.n - cfg.pinned) > 0) ? max(0, cfg.n - 2) : max(0, cfg.n - 1))
            + SafariMetrics.TabBar.compactTrackEdgeInset * 2
        for delta in stride(from: 150.0, through: 620.0, by: 2.5) {
            try verifyFocusPair_INV015(
                availableSpan: baseChrome + CGFloat(delta),
                estimatedWindowWidth: 1280,
                tabCount: cfg.n,
                pinnedCount: cfg.pinned,
                activeIsPinned: cfg.activeIsPinned,
                context: "edge(n=\(cfg.n),p=\(cfg.pinned),ap=\(cfg.activeIsPinned),usable~=\(delta))"
            )
        }
    }
}

// MARK: - Shard_INV_015

@MainActor
public final class Shard_INV_015: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantProof(
            invId: "INV-015",
            title: "SafariMetrics Compact Tab Width & Track Distribution Formula"
        ) { prng, trial in
            if trial == 0 {
                try runDenseGridSweep_INV015()
            }

            let n = prng.nextInt(in: 0...20)
            let pinned = n == 0 ? prng.nextInt(in: 0...2) : prng.nextInt(in: -1...(n + 1))
            let activeIsPinned = prng.nextBool()
            let winW = prng.nextDouble(in: 300.0...2800.0)
            let avail = prng.nextBool(probability: 0.15)
                ? prng.nextDouble(in: 0.0...180.0)
                : prng.nextDouble(in: 160.0...2200.0)

            try verifyFocusPair_INV015(
                availableSpan: CGFloat(avail),
                estimatedWindowWidth: CGFloat(winW),
                tabCount: n,
                pinnedCount: pinned,
                activeIsPinned: activeIsPinned,
                context: "prng(trial=\(trial),n=\(n),p=\(pinned),ap=\(activeIsPinned),w=\(winW),a=\(avail))"
            )
        }
    }
}
