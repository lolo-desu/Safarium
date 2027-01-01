# Safarium Implicit Invariants Catalog (`INV-001` .. `INV-027`)

> **Canonical Verification Command:** `python3 Tests/Runners/run_invariants.py --require-all-27`  
> **Latest Verified Run (`HEAD` baseline `3e8fb53` + working-tree fixes):**  
> `Invariants checked=29 | Proven(PASS/PROVEN)=6 | Counterexamples(COUNTEREXAMPLE_VERIFIED)=23 | Failed=0 | INV-001..027 coverage=27/27`

---

## 1. Methodology & Verification Summary

### 1.1 Verification Architecture
Safarium's implicit invariants are specified and mechanically checked across three native implementation layers—SwiftUI/AppKit/Model (`Sources/Safarium/`), C++/Objective-C++ (`Sources/CEFBridge/`, `Sources/NativeChromiumABI/`), and build/automation/patch tooling (`Scripts/`, `chromium/patches/`)—using the deterministic `PropertyTestKit` harnesses:

- **Harnesses:** `Tests/Fixtures/PropertyTestKit.swift` (Swift), `Tests/Fixtures/property_test_kit.hpp` (C++17 / Objective-C++), and `Tests/Fixtures/property_test_kit.py` (Python 3).
- **Determinism:** All harnesses share an identical 64-bit `SplitMix64` PRNG seeded from `DEFAULT_SEED = 0x5AFA121020260001` (with per-shard derived seeds).
- **Runner (`Tests/Runners/run_invariants.py`):** Discovers every shard under `Tests/Invariants/proofs/` and `Tests/Invariants/counterexamples/`, compiles Swift shards directly against active `Sources/Safarium/**/*.swift` (excluding deleted/CEF-legacy files) + `Sources/NativeChromiumABI/SafariumChromeABI.h`, compiles C++ shards against `Sources/CEFBridge/TrackerBlocker.mm`, runs Python shards in isolated contexts, enforces `--require-all-27` coverage (`INV-001`..`INV-027`), and exits `0` iff every `proof` yields `PROVEN`/`PASS` and every `counterexample` reproduces `COUNTEREXAMPLE_VERIFIED`.
- **Note on Baseline vs. Working Tree:** Throughout per-invariant specs (`docs/invariants/INV_*.md`), `3e8fb53` denotes the committed git `HEAD` baseline prior to the R2/M3/M4 remediations, whereas working-tree checks verify the current live sources (referred to as `HEAD` in the individual docs). Where earlier defects were fixed in the working tree (e.g., `INV-006`, `INV-009`, `INV-015`, `INV-021`, and partial clauses in `INV-001`, `INV-003`, `INV-005`, `INV-007`, `INV-008`, `INV-010`, `INV-012`, `INV-013`, `INV-014`, `INV-016`, `INV-019`, `INV-020`, `INV-022`, `INV-023`, `INV-024`), both the proven/fixed clauses and any remaining counterexamples are documented explicitly.

### 1.2 Overall Coverage Counts
- **Total Invariants Specified:** `27 / 27` (`INV-001` .. `INV-027`)
- **Executable Checks Registered:** `29` (`INV-023` registers 2 `proof` guards + 1 `counterexample` check)
- **`PROVEN` (Pure Proof Shards):** `4` (`INV-006`, `INV-009`, `INV-015`, `INV-021`) + `2` proven sub-guards in `INV-023` = **`6` `PROVEN`**
- **`COUNTEREXAMPLE_VERIFIED`:** `23` (covering `INV-001`..`INV-005`, `INV-007`..`INV-008`, `INV-010`..`INV-014`, `INV-016`..`INV-020`, `INV-022`, `INV-023` `safari-sync` race, `INV-024`..`INV-027`)
- **Failed Checks:** `0`

---

## 2. Master Summary Table (`INV-001` .. `INV-027`)

| ID | Title / Subsystem | Precise Formal Statement Summary | Outcome | Verification Artifacts | Reproduction Filter |
|---|---|---|---|---|---|
| `INV-001` | Window Tab Array, Active Tab Identity, Group Membership & Pinned Partitioning (`AppState` / `SafariumUIEntryPoint`) | For all windows $w$: $T_w = \emptyset \iff w.\text{activeTabId} = \text{nil}$, active tab belongs to `visibleTabs` (`groupId == selectedTabGroupId`), pinned tabs form a contiguous prefix, and tab UUIDs are globally unique. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_001.swift`<br>`docs/invariants/INV_001.md` | `--filter INV-001` |
| `INV-002` | `AppState.handleToLocation` Bijection & Tab-Order Isomorphism with Engine (`AppState` / `NativeChromiumEngineAdapter` / `SafariumUIEntryPoint`) | `handleToLocation[h] == (w.id, t.id)` iff $t \in w.\text{tabs} \land t.\text{engineHandle} == h$, per-window browser ownership holds, native handle sequences match Chromium `TabStrip(browser(w))`, and removals are atomic. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_002.swift`<br>`docs/invariants/INV_002.md` | `--filter INV-002` |
| `INV-003` | URL Normalization vs. Search Query Classification Parity & IP/Scheme Accuracy (`BrowserDataModels`) | $\forall s, e:\; \text{isSearchQuery}(s) \iff \text{normalizedURLOrSearch}(s, e) = e.\text{searchURL}(\text{trim}(s))$; IPv4/IPv6 literals and non-slash schemes (`mailto:`, `data:`) are not misclassified, and decimals (`3.14`) are treated as searches. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_003.swift`<br>`docs/invariants/INV_003.md` | `--filter INV-003` |
| `INV-004` | History Deduplication, Uniqueness, 2000-Entry Cap & Descending Order (`AppState` / `PersistenceManager`) | Observable newest-first history $H$ has $|H| \le 2000$, canonical URL uniqueness, descending `visitedAt`, and bijection with `(historyBuffer, historyHeadOffset, historyActiveCount, historyIndexByURL)`. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_004.swift`<br>`docs/invariants/INV_004.md` | `--filter INV-004` |
| `INV-005` | Bookmarks Tree Acyclicity, Unique IDs & Favorites Folder Consistency (`BrowserDataModels` / `AppState` / `BookmarksTreeView`) | Bookmark forest is acyclic with globally unique UUIDs; `favoriteBookmarks`/`addFavorite` honor `settings.favoritesFolderName`; `BookmarksTreeView.folderPath` references only existing folders. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_005.swift`<br>`docs/invariants/INV_005.md` | `--filter INV-005` |
| `INV-006` | Atomic JSON Persistence, Serialization Threading & Schema Roundtrip (`PersistenceManager` / `BrowserDataModels`) | Concurrent `save`/`flushSync`/`load` are race-free and atomic; `ToolbarConfig`/`StartPageConfig`/`BrowserSettings` decode resiliently preserving structural invariants; `FastJSON.appendInt` and model roundtrips are lossless over `Int.min...Int.max`. | `PROVEN` | `Tests/Invariants/proofs/INV_006.swift`<br>`docs/invariants/INV_006.md` | `--filter INV-006` |
| `INV-007` | Private Browsing Isolation & Reading List Consistency (`AppState` / `SafariAddressBarView` / `ReadingListView` / `StartPageView`) | Private windows leak zero history, recent searches, closed tabs, or tracker stats; opening unread Reading List items from any UI entry consistently marks `isRead = true`, and `addToReadingList` deduplicates canonically. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_007.swift`<br>`docs/invariants/INV_007.md` | `--filter INV-007` |
| `INV-008` | C ABI Pointer, `Unmanaged` Context & Callback Lifetime Safety (`NativeChromiumEngineAdapter` / `SafariumUIEntryPoint` / Chromium Bridge) | Every `Unmanaged.passRetained` `CallbackBox<T>` is balanced by at most/eventually one `takeRetainedValue()`; controller closures never trap post-teardown; C++ host deterministically calls `ui_api_.on_shutdown`. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_008.swift`<br>`docs/invariants/INV_008.md` | `--filter INV-008` |
| `INV-009` | C ABI Version & `struct_size` Compatibility Check (`SafariumChromeABI.h` / `NativeChromiumEngineAdapter` / `SafariumChromeBridgeImpl`) | Swift and C++ ABI headers are byte-identical; both `SafariumUIEntryPoint` and `SafariumChromeBridgeImpl::EnsureFrameworkLoaded` validate `abi_version == SAFARIUM_ABI_VERSION (1)` and `struct_size` (`Host=376`, `UI=152`). | `PROVEN` | `Tests/Invariants/proofs/INV_009.swift`<br>`docs/invariants/INV_009.md` | `--filter INV-009` |
| `INV-010` | Re-Entrancy Guards & Host/Swift Tab-Selection Synchronization (`NativeChromiumEngineAdapter` / `AppState` / `SafariumUIEntryPoint`) | Host callbacks never re-enter `select_tab` synchronously; same-turn `showTab` calls coalesce; `createTab`/`navigate` do not desync pre-append callbacks or background focus; `showTab;destroyTab` and `closeTab` preserve target selection. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_010.swift`<br>`docs/invariants/INV_010.md` | `--filter INV-010` |
| `INV-011` | `TabStripModel` Index Bounds & `SeparateFullscreenSession` Restoration (`SafariumChromeBridge` / `SafariumUIEntryPoint`) | `onTabMoved`/`onTabRemoved` preserve tab identity and resources without Start Page/`afterTabId` index aliasing; `SeparateFullscreenSession` never drops `video_wc` or leaves dangling `raw_ptr`s; `EnsureSafariumCustomFullscreenMethods` installs on every delegate `Class`. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_011.py`<br>`docs/invariants/INV_011.md` | `--filter INV-011` |
| `INV-012` | Legacy `CEFBridgeEngine` Lifecycle, Threading & `TabRecord` Matching (`CEFBridgeEngine.mm` / `CEFEngineAdapter.swift`, baseline `3e8fb53`, deleted in R2) | Every `createTabWithId` binds 1-to-1 with its own `CefBrowser`; all `CefRegistration`/`CefBrowser` refs drop before `CefShutdown()`; closed handles cannot be resurrected (`handle(for:)`). | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_012.py`<br>`docs/invariants/INV_012.md` | `--filter INV-012` |
| `INV-013` | Fullscreen State Machine & Viewport Reveal Synchronization (`AppState` / `SafariWindowController` / `SafariumUIEntryPoint`) | `isTabFullscreen ==> isWindowFullscreen`, `shouldShowFullscreenToolbar == !isTabFullscreen`, menu-bar reveal shifts viewport identically across SwiftUI & AppKit, and separate-fullscreen sets remain subsets of live tab IDs without dead fields. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_013.swift`<br>`docs/invariants/INV_013.md` | `--filter INV-013` |
| `INV-014` | Snapshot Lifecycle & Thumbnail Memory/Cancellation Safety (`AppState` / `SafariumUIEntryPoint` / `NativeChromiumEngineAdapter`) | `tabThumbnails.keys`, `thumbnailCaptureTasks.keys`, and `w.separateFullscreenSnapshots.keys` remain subsets of live tab IDs, with immediate task cancellation and snapshot cleanup on `closeTab`, `onTabRemoved`, and `unregisterWindow`. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_014.swift`<br>`docs/invariants/INV_014.md` | `--filter INV-014` |
| `INV-015` | `SafariMetrics` Compact Tab Width & Track Distribution Formula (`SharedUIPrimitives` / `SafariTabBarView`) | `CompactTabWidthMath.compute` satisfies $0 \le \text{trackWidth} \le A$, exact `dividerCount` parity, $\ge 140\text{ pt}$ active & $\ge 44\text{ pt}$ inactive widths when non-scrolling, exact width sum conservation (`trackWidth == inner + 6`), and focus monotonicity. | `PROVEN` | `Tests/Invariants/proofs/INV_015.swift`<br>`docs/invariants/INV_015.md` | `--filter INV-015` |
| `INV-016` | Traffic-Light `26.0 pt` Vertical Alignment & Fullscreen Transition Invariants (`SharedUIPrimitives` / `SafariToolbarView` / `SafariumUIEntryPoint`) | Windowed traffic lights sit at `topDist = 26.0 ± 0.5 pt` (`15.0 pt` in Settings) without recursion; fullscreen hover renders at most one traffic-light cluster targeting strictly the owning `NSWindow`, and hides it on retract. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_016.swift`<br>`docs/invariants/INV_016.md` | `--filter INV-016` |
| `INV-017` | Focus-Ring Geometry & Unconditional View-Tree Stability (`SafariAddressBarView` / `SafariToolbarView`) | Focused address-bar `3.5 pt` ring draws strictly outside the glass capsule via `strokeBorder(..., lineWidth: 3.5).padding(-3.5)`, and `FocusAwareURLTextField` stays mounted without teardown across focus toggles and `1 <-> 2` Compact tab transitions. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_017.swift`<br>`docs/invariants/INV_017.md` | `--filter INV-017` |
| `INV-018` | Sidebar Inset / Width Bounds & Viewport Gutter Consistency (`SafariMetrics` / `SafariWindowController` / `StartPageView` / `TabOverviewView`) | `minWidth <= w_sb <= maxWidth` and all sidebar-visible consumers (`SafariMetrics`, `SafariWindowController`, `SafariumUIEntryPoint`, `StartPageView`, `TabOverviewView`) agree on a single leading occupation $L_{\text{sb}}$. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_018.swift`<br>`docs/invariants/INV_018.md` | `--filter INV-018` |
| `INV-019` | `SafariumOverlayHostingView` Z-Order, `NSGlassEffectView` & Hit-Testing Invariants (`SafariumUIEntryPoint` / `SafariMetrics` / Chromium Bridge) | `SafariumOverlayHostingView` sits stably above `WebContentsViewCocoa` without detach; `SafariNSGlassHost` clears `safeAreaRegions`/`sizingOptions`; `hitTest` returns `nil` in the webpage slot iff Chromium's viewport is actually visible (`WebVisible`). | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_019.swift`<br>`docs/invariants/INV_019.md` | `--filter INV-019` |
| `INV-020` | Dark/Light Active/Inactive Contrast & Adaptive Wallpaper Color Scheme (`SettingsStore` / `StartPageView` / `SafariToolbarView` / `SafariAddressBarView`) | Toolbar, tab bar, address bar, and `SafariSearchSuggestionsOverlay` share identical effective `colorScheme`; Start Page cards respect `effectiveForegroundColorScheme`; `SettingsStore.adaptiveBackgroundColorScheme` updates on system theme changes even when viewing webpages. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_020.swift`<br>`docs/invariants/INV_020.md` | `--filter INV-020` |
| `INV-021` | TrackerBlocker Domain Boundary, Multi-Label Public Suffix & Strict RFC1918 IPv4 Filtering (`TrackerBlocker.mm`) | `IsTrackerOrAdHost` enforces non-empty dot label boundaries (rejecting `.doubleclick.net`) and 91-entry two-label PSL isolation (`com.cn`, `co.uk`, `pe.kr`, `plc.uk`, `re.kr`, `sh.cn`, etc.); `ShouldUpgradeToHTTPS` strips userinfo at last `@`, validates IPv6 `]` authority boundaries, and strictly exempts only `localhost`/`*.localhost`/`*.local`/`[::1]`/`0.0.0.0`/`127.0.0.0/8`/`10.0.0.0/8`/`172.16.0.0/12`/`192.168.0.0/16`. | `PROVEN` | `Tests/Invariants/proofs/INV_021.cpp`<br>`docs/invariants/INV_021.md` | `--filter INV-021` |
| `INV-022` | Legacy CEF Helper Bundle & `CefMainArgs` Lifetime Invariants (`CEFBridgeEngine.mm` / `SafariumHelperMain.mm`, baseline `3e8fb53`, deleted in R2) | `CefMainArgs` `argv` pointers stay live across `CefInitialize`; framework and 5 Helper bundles resolve portably for both `.app` and non-bundled test executables without hardcoded `/Volumes/XcodeDev` paths. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_022.py`<br>`docs/invariants/INV_022.md` | `--filter INV-022` |
| `INV-023` | `vdesktop_ctl.py` Session Isolation & Window/Coordinate Synchronization (`Scripts/vdesktop_ctl.py` / `Scripts/cleanup_vdesktop.sh`) | All vdesktop commands abort if `uid == 501` (`milo`); `move-pt`/`scroll-pt`/`click-pt` raise target window via `kAXRaiseAction`; `findAXWindow` disambiguates equal-sized windows via `targetWid`; `safari-sync` must not overwrite JSONs while `Safarium` is running. | `PROVEN + COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_023.py`<br>`docs/invariants/INV_023.md` | `--filter INV-023` |
| `INV-024` | Build Script Partitioning & Chromium Patch Hook Wiring (`Scripts/build_native_ui_framework.sh` / `chromium/patches/safarium/*.patch`) | Build script portably compiles active native Swift sources excluding CEF files; `chromium/patches/series` passes `git apply --check`; all declared C++ bridge hooks are wired and `dialog_top_` is computed dynamically. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_024.py`<br>`docs/invariants/INV_024.md` | `--filter INV-024` |
| `INV-025` | Autocomplete Prefix Highlighting Grapheme Safety (`SafariAddressBarView.formattedTitleText`) | When `!isSelected && !trimmed.isEmpty`, prefix highlighting matches `title.range(of: trimmed, options: [.caseInsensitive, .anchored])` and splits on a valid Extended Grapheme Cluster boundary without `trimmed.count` indexing errors. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_025.swift`<br>`docs/invariants/INV_025.md` | `--filter INV-025` |
| `INV-026` | `TabOverviewView` Hero Lifecycle & Grid Column Edge Case (`TabOverviewView` / `SafariToolbarView` / `SafariumUIEntryPoint`) | $1 \le \text{columns}(W, N) \le N$ ($N=1$ centered single column), `totalGridW <= W` (`gridStartX >= 0`), and delayed hero close timers neither abort early via synchronous `selectTab` nor clobber reopened sessions (generation-token guarded). | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_026.swift`<br>`docs/invariants/INV_026.md` | `--filter INV-026` |
| `INV-027` | `addressBarAnchorRect` & `suggestionsDropdownFrame` Coordinate & Dismiss Invariant (`AppState` / `SafariAddressBarView` / `SafariWindowController` / `SafariumUIEntryPoint`) | Outside clicks dismiss `isAddressBarFocused` even when `addressBarAnchorRect` is `.zero`/degenerate; `addressBarAnchorRect` resets on unmount/disappear and never retains stale frames across `1 <-> 2` Compact layout swaps. | `COUNTEREXAMPLE_VERIFIED` | `Tests/Invariants/counterexamples/INV_027.swift`<br>`docs/invariants/INV_027.md` | `--filter INV-027` |

---

## 3. Detailed Per-Invariant Specifications & Verification Evidence

### INV-001: Window Tab Array, Active Tab Identity, Group Membership & Pinned Partitioning

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x1b8bc42646fbcd83`, `36.89 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`BrowserWindowState`, `AppState.registerWindow`, `createTab`, `selectTab`, `closeTab`, `togglePinTab`, `moveTab`, `reorderTab`, `deleteTabGroup`, `selectTabGroup`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`SafariumNativeUIController.onBrowserCreated`, `onTabInserted`, `onTabActivated`, `onTabMoved`, `onTabRemoved`, `onTabPinnedChanged`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_001.swift`, `docs/invariants/INV_001.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-001`

#### Formal Specification
For every live `BrowserWindowState` $w \in \text{appState.windows}$ with tab sequence $T_w = w.\text{tabs}$:
1. **Active Tab Identity & Non-Dangling Selection:**
   $$T_w = \emptyset \implies w.\text{activeTabId} = \text{nil}, \qquad T_w \neq \emptyset \implies \bigl(w.\text{activeTabId} \neq \text{nil} \land \exists\, t \in T_w : t.\text{id} = w.\text{activeTabId}\bigr).$$
2. **Group Membership (Active-Visible Coherence):**
   $$w.\text{activeTabId} = \text{id} \implies \exists\, t \in T_w : \bigl(t.\text{id} = \text{id} \land t.\text{groupId} = w.\text{selectedTabGroupId}\bigr)$$
   (equivalently `activeTab` is in `visibleTabs`).
3. **Pinned Prefix Partitioning:**
   $$\forall\, 0 \le i < j < |T_w|:\quad \neg T_w[i].\text{isPinned} \implies \neg T_w[j].\text{isPinned}.$$
4. **UUID Uniqueness:** All `t.id` within each window and across distinct windows $w_1 \neq w_2$ are pairwise disjoint.

#### Assumptions & Scope
Covers both Swift-side `AppState` mutations and Chromium-to-Swift callback mutations in `SafariumNativeUIController`.

#### Holding Clauses & Concrete Counterexample Witnesses
- **Holding on working tree:** `AppState.createTab(..., afterTabId:)`, `AppState.reorderTab`, `AppState.togglePinTab`, `AppState.closeTab` (clears `w.activeTabId = nil` when `w.tabs.isEmpty && windows.count > 1`), and `SafariumNativeUIController.onTabRemoved` (selects fallback from `remVis` then `win.tabs` and syncs `selectedTabGroupId`).
- **Counterexamples reproduced by `Shard_INV_001`:**
  1. **Clause 1 (`AppState` empty-window reuse + `createTab(select: false)`):** With `windows.count == 2` and `onWindowShouldClose == nil`, closing the sole tab in `w2` leaves `w2` in `windows` with `tabs == []` and `activeTabId == nil`; subsequent `createTab(in: w2, urlString: "https://example.com/bg", select: false)` produces `w2.tabs.count == 1` while `w2.activeTabId == nil`.
  2. **Clause 3 (`SafariumNativeUIController.onTabMoved`):** Inserting `[pinned, unpinned]` and calling `on_tab_moved(..., fromIndex: 0, toIndex: 1)` moves the pinned tab behind the unpinned tab (`[unpinned, pinned]`).
  3. **Clause 3 (`SafariumNativeUIController.onTabPinnedChanged`):** Calling `on_tab_pinned_changed(..., tab1, isPinned: true)` on `[unpinned0, unpinned1]` sets `tabs[1].isPinned = true` in place (`[unpinned, pinned]`).
  4. **Clause 3 (`SafariumNativeUIController.onTabInserted`):** Calling `on_tab_inserted(..., index: 0, isPinned: false)` on `[pinned0]` inserts an unpinned tab at index `0` (`[unpinned, pinned]`).

---

### INV-002: `AppState.handleToLocation` Bijection & Tab-Order Isomorphism with Engine

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xe2aef7694cbe7844`, `68.95 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`196`, `221–222`, `242–261`, `276–321`)
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`227–251`, `394–420`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`485–493`, `504–568`)
  - `Sources/NativeChromiumABI/SafariumChromeABI.h` (`175–186`, `310–329`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_002.swift`, `docs/invariants/INV_002.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-002`

#### Formal Specification
Let $\tau: \text{BrowserTabHandle} \rightharpoonup \text{SafariumTabId}$ and $\beta: \text{SafariumTabId} \rightharpoonup \text{SafariumBrowserId}$ be `NativeChromiumEngineAdapter`'s mappings:
1. **Bijection:** $\text{handleToLocation}[h] = (w.\text{id}, t.\text{id}) \iff \bigl(w \in W \land t \in w.\text{tabs} \land t.\text{engineHandle} = h\bigr)$, with no shared handles.
2. **Per-Window Browser Ownership:** $\forall w \in W, t \in w.\text{tabs}:\; t.\text{engineHandle} = h \implies \beta(\tau(h)) = \text{browser}(w)$.
3. **Tab-Order Isomorphism:** $\bigl[\tau(t.\text{engineHandle}) \mid t \in w.\text{tabs},\; t.\text{engineHandle} \neq \text{nil}\bigr] = \text{TabStrip}(\text{browser}(w))$.
4. **Atomic Tab Removal Symmetry:** `onTabRemoved` unregisters `handleToLocation`, removes the `TabItem`, and leaves no orphaned `engineHandle`.

#### Assumptions & Scope
Driven against compiled `AppState`, `NativeChromiumEngineAdapter`, `SafariumUIEntryPoint`, and a stateful mock `SafariumHostAPI` tracking per-browser `TabStrip` arrays.

#### Counterexample Witnesses (`Shard_INV_002`)
1. **CE1 (Lazy Start Page `navigate` order inversion):** `registerWindow` creates Start Page `tab0` (`engineHandle == nil`), `createTab` creates `tab1` (`hostTabId = 101`, `TabStrip = [101]`), then `navigate(tab0)` invokes `hostAPI.create_tab(..., insert_index: -1)`, producing Swift order `[102, 101]` vs. Chromium `TabStrip = [101, 102]`.
2. **CE2 (`createTab(afterTabId:)` / `duplicateTab` order mismatch):** Inserting `tabMid` (`103`) after `tabA` (`101`) places it at Swift index `1` (`[101, 103, 102]`) while `NativeChromiumEngineAdapter.createTab` passes `insert_index: -1` (`TabStrip = [101, 102, 103]`).
3. **CE3 (Cross-browser tab leak on non-active window):** With `activeBrowserId = 2` (`win2`), `appState.createTab(in: win1, ...)` calls `hostAPI.create_tab(2, ...)` (`activeBrowserId`), placing `hostTabId = 103` in `browserId = 2` while binding `handle` into `win1.tabs` and `handleToLocation[handle] = (win1.id, tab.id)`.
4. **CE4 (`onTabRemoved` destroys bijection):** Invoking `on_tab_removed(b2, tabId: 103)` removes `handleToLocation[handle]` globally while searching only `win2.tabs`, leaving `win1.tabs` holding a tab with an orphaned `engineHandle` whose subsequent `didUpdateNavigationState` updates are silently dropped. (Additionally, `onTabRemoved` bypasses `AppState.closeTab`, leaving `thumbnailCaptureTasks` and `recentlyClosedTabs` un-updated, and `togglePinTab`/`reorderTab` do not sync to `hostAPI`.)

---

### INV-003: URL Normalization vs. Search Query Classification Parity & IP/Scheme Accuracy

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x8f059da47b478e2d`, `29.34 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/BrowserDataModels.swift` (`SafariumURL.maybeUniWS`, `trimBounds`, `classifyBytes`, `normalizeTrimmed`, `normalizedURLOrSearch`, `isSearchQuery`, `buildSearchURL`, `percentEncodeQuery`, `SearchEngineKind.searchPrefix` / `searchURL`)
  - Callers in `Sources/Safarium/Models/AppState.swift` and `Sources/Safarium/Chrome/SafariAddressBarView.swift`
- **Artifacts:** `Tests/Invariants/counterexamples/INV_003.swift`, `docs/invariants/INV_003.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-003`

#### Formal Specification
Let $\text{trim}(s) = s.\text{trimmingCharacters}(\text{in}: .\text{whitespacesAndNewlines})$:
1. **Classification–Normalization Parity:**
   $$\forall s \in \text{String},\; \forall e \in \text{SearchEngineKind}:\quad \text{SafariumURL.isSearchQuery}(s) = \text{true} \iff \text{SafariumURL.normalizedURLOrSearch}(s, e) = e.\text{searchURL}(\text{trim}(s)).$$
2. **Domain / IP / Scheme Classification Accuracy:** Valid IPv4 literals, bracketed IPv6 literals, and non-slash URI schemes (`mailto:`, `data:`) are classified accurately without false search conversion or `"https://"` prefixing; plain decimal numbers (`"3.14"`) are treated as searches.

#### Assumptions & Scope
Structural parity proof covers all Swift `String` inputs and all 5 `SearchEngineKind` values; empirical checks verify 500 randomized trials $\times$ 5 engines plus Unicode whitespace/non-ASCII cases.

#### Proof of Parity & Counterexample Witnesses (`Shard_INV_003`)
- **Parity Proof (HOLDS unconditionally, including `maybeUniWS` recursion fix):** Both `normalizedURLOrSearch` and `isSearchQuery` delegate to `classifyBytes(_:_:trimmed:)`. When `trimBounds` returns `nil` on `maybeUniWS` bytes (`0xC2, 0xE1, 0xE2, 0xE3, 0xEF`), both callers pass `trimmed: true` after a single `trimmingCharacters` pass, guaranteeing termination in $\le 2$ passes for `"€"`, `"あ"`, `"©"`, and `"\u{00A0}€\u{3000}"`. Case analysis over `InputKind` shows `.search` produces exact `e.searchURL(trim(s))` (identical `searchPrefix` and `isQueryAllowed` percent-encoding) while all non-`.search` kinds produce outputs syntactically disjoint from every engine's `searchURL`.
- **Classification Accuracy Counterexamples (VIOLATED):**
  1. `ipv4`: `"1.1.1.1"` $\implies$ `isSearchQuery == true` (`https://www.google.com/search?q=1.1.1.1`) because `classifyBytes` requires `(le - ls) >= 2` on the last dot segment.
  2. `ipv6`: `"[2001:db8::1]"` $\implies$ `isSearchQuery == true` (only `"[::1]"` prefix is checked).
  3. `decimal`: `"3.14"` $\implies$ `isSearchQuery == false` (`"https://3.14"`) because `segs == 2` and `"14"` has length `2`.
  4. `mailto`: `"mailto:user@example.com"` $\implies$ `isSearchQuery == false` (`"https://mailto:user@example.com"`).
  5. `data`: `"data:text/html,hi"` $\implies$ `isSearchQuery == true` (no `"://"` and no `'.'`).

---

### INV-004: History Deduplication, Uniqueness, 2000-Entry Cap & Descending Order

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x3501387077efd90e`, `314.97 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`147–156`, `167–170`, `201–210`, `427–453`, `469–486`)
  - `Sources/Safarium/Models/PersistenceManager.swift` (`96–111`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_004.swift`, `docs/invariants/INV_004.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-004`

#### Formal Specification
For newest-first history $H = \text{appState.history}$ backed by `(historyBuffer, historyHeadOffset, historyActiveCount, historyIndexByURL)`:
1. **Canonical Uniqueness:** $\forall 0 \le p < q < |H|:\; \text{canon}(H[p].\text{urlString}) \neq \text{canon}(H[q].\text{urlString})$.
2. **Cap:** $|H| \le 2000$.
3. **Descending Order:** $\forall 0 \le p < q < |H|:\; H[p].\text{visitedAt} \ge H[q].\text{visitedAt}$.
4. **Buffer Bijection ($\Phi_{\text{buf}}$):** `historyIndexByURL` maps active URLs 1-to-1 to non-`nil` slots in `historyBuffer[historyHeadOffset ..< count]`, whose reverse traversal equals $H$.

#### Assumptions & Scope
Conditional induction holds if initial load/`history.setter` establish clean state, URLs are exact-string keyed, and wall clock `Date()` is monotonic. Real `AppState` + `PersistenceManager` violates all three preconditions.

#### Proof & Counterexample Witnesses (`Inv004_HistoryInvariants`)
- **Conditional Induction:** `clearHistory()`, `recordHistoryVisit()`, `compactHistoryBufferIfNeeded()`, `deleteHistoryEntry()`, and `pruneExpiredHistory()` preserve $\Phi_{\text{buf}}$, $|H| \le 2000$, exact-URL uniqueness, and non-decreasing buffer order *assuming* preconditions (P1)–(P3).
- **Counterexamples reproduced:**
  1. **CE-1 (`AppState.init` on `history.json`):** Seeding 2,006 entries with duplicate `"https://dup.example.com"` and ascending `visitedAt` loads `count = 2006 > 2000`, `dup = 2`, `unique = 2005`, `descending = false`; revisiting `"https://dup.example.com"` hits the existing-URL branch without running the eviction loop, leaving `postRevisitCount = 2006`.
  2. **CE-2 (`AppState.history` setter):** Assigning 2,003 entries with duplicates and ascending timestamps persists `count = 2003 > 2000`, `dup = 2`, `descending = false`.
  3. **CE-3 (Non-canonical URLs):** Recording `"https://apple.com"`, `"https://apple.com/"`, and `"https://Apple.com"` creates `3` distinct history entries.
  4. **CE-4 (Backward clock skew):** Recording a visit when an entry has a future `visitedAt` (`now + 3600`) places `history[0].visitedAt < history[1].visitedAt`.

---

### INV-005: Bookmarks Tree Acyclicity, Unique IDs & Favorites Folder Consistency

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x438f03d195de1707`, `20.57 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/BrowserDataModels.swift` (`BookmarkItem`, `BrowserSettings.favoritesFolderName`)
  - `Sources/Safarium/Models/AppState.swift` (`203`, `211–213`, `364–416`)
  - `Sources/Safarium/Models/PersistenceManager.swift` (`92–104`)
  - `Sources/Safarium/Sidebar/BookmarksTreeView.swift` (`22–25`, `47–48`, `97`, `141–149`)
  - `Sources/Safarium/Settings/GeneralSettingsPane.swift` (`39`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_005.swift`, `docs/invariants/INV_005.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-005`

#### Formal Specification
1. **Acyclicity:** Parent-child relation $u \to v \iff v \in u.\text{children}$ on `appState.bookmarks` forms a finite directed acyclic forest.
2. **ID Uniqueness:** All `item.id` across `nodes(appState.bookmarks)` are pairwise distinct.
3. **Favorites Folder Consistency:** `favoriteBookmarks` and `addFavorite` dynamically respect `settingsStore.settings.favoritesFolderName`.
4. **Sidebar Path Validity:** Every UUID in `BookmarksTreeView.folderPath` refers to a live folder in `appState.bookmarks`.

#### Proof of Holding Clauses & Counterexample Witnesses (`Shard_INV_005`)
- **Acyclicity (PROVEN):** `BookmarkItem` is a Swift value-type `struct` forming the initial algebra $\mu X.\, M \times \text{List}(X)$; `v.children.append(v)` snapshots `v` by value (`h(v') = h(v) + 1`), and finite JSON buffers bound nesting below $N/2$ (`maxDepth = 5` verified empirically).
- **Sidebar `folderPath` Validity (`M4b-1`, HOLDS for unique IDs):** `BookmarksTreeView.pruneFolderPath()` runs on `.onAppear`, `.onChange(of: appState.bookmarks)`, and `navigateBack()`.
- **Counterexamples reproduced:**
  1. **`favoritesFolderName` ignored:** Setting `settingsStore.settings.favoritesFolderName = "书签菜单"` still yields `favoriteBookmarks == ["DefaultFavSite"]` (from hardcoded `"个人收藏"`), remains stale even after mutating `"书签菜单"` to bump `bookmarksVersion`, and `addFavorite(title: "AddedViaAPI", ...)` appends into `"个人收藏"`.
  2. **Duplicate UUIDs on `bookmarks.json` load:** Loading two folders each holding a bookmark with `id = 11111111-2222-3333-4444-555555555555` (`"FirstMatch"` vs `"SecondMatch"`) succeeds (`x2`), after which `updateBookmark` mutates only `"FirstMatch"` (`"UpdatedFirst"`), `bookmark(for:)` returns `"SecondMatch"` (last DFS write), and `deleteBookmark` deletes both.

---

### INV-006: Atomic JSON Persistence, Serialization Threading & Schema Roundtrip

- **Outcome:** `PROVEN` (`[swift]`, `trials_run=100`, `seed=0x3580af73d5eca280`, `167.30 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/PersistenceManager.swift` (`35–105`)
  - `Sources/Safarium/Models/BrowserDataModels.swift` (`433–456`, `477–501`, `593–637`)
  - `Sources/Safarium/Models/AppState.swift` (`155–176`, `566–567`)
- **Artifacts:** `Tests/Invariants/proofs/INV_006.swift`, `docs/invariants/INV_006.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-006`

#### Formal Specification
1. **Thread-Safe Atomic Persistence:** Concurrent `save(synchronous: true/false)`, `load`, and `flushSync()` across queues are race-free; after `flushSync()`, `hasPendingWrites == false` and `load` recovers the latest written generation.
2. **Resilient Schema Decoding:** Any JSON object decodes without throwing into a valid `ToolbarConfig` (contains `.addressBar`; non-space kinds unique), `StartPageConfig` (`Set(sectionOrder) == Set(allCases)`, `count == 5`, `enabledSections ⊆ sectionOrder` deduplicated), and `BrowserSettings` (per-key `c.opt(key, default)` isolation).
3. **JSON Roundtrip & `FastJSON`:** `FastJSON.appendInt` emits valid RFC 8259 decimal tokens for all `v ∈ Int.min...Int.max`; all models roundtrip via `PersistenceManager` and decode `3e8fb53` ISO8601 timestamps.

#### Assumptions & Scope
Swift value types provide snapshot isolation on enqueue; `NSLock` (`stateLock`) + serial `ioQueue` + monotonic `writeGenerations` + `isoLock` govern all persistence metadata and disk writes.

#### Proof Strategy (`INV_006.swift`)
- **Mutual exclusion & monotonic generation proof:** Every write inserts `(nextGen, encode)` under `stateLock`; `flushPendingOnIOQueue()` on serial `ioQueue` snapshots `pendingWrites` and erases `filename` only if `pendingWrites[filename]?.gen == item.gen`, preventing stale flushes from dropping newer writes; `flushSync()` serializes behind any active flush via `ioQueue.sync`.
- **`FastJSON.appendInt` boundary proof:** Special-cases `0` and `Int.min` (before `0x2D` / two's-complement negation), keeping `-v ∈ [1, Int.max]`.
- **Empirical proof checks (100 trials):** Exhaustive $2^5 \times 2^5 = 1024$ `StartPageConfig` subset matrix; `ToolbarConfig` empty/corrupt/duplicate/fuzzed objects; `BrowserSettings` `{}` + 59 single-key drop/corrupt tests; `Int.min...Int.max` & `PrivacyStats` ring wrap & ISO8601 roundtrips; 6-queue concurrent `save`/`load`/`flushSync` stress test.

---

### INV-007: Private Browsing Isolation & Reading List Consistency

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x1c325fcdb7680491`, `587.55 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`237–323`, `394–497`, `597–633`)
  - `Sources/Safarium/Chrome/SafariAddressBarView.swift` (`283–294`, `355–385`)
  - `Sources/Safarium/Sidebar/ReadingListView.swift` (`62`)
  - `Sources/Safarium/StartPage/StartPageView.swift` (`234–247`, `333–348`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_007.swift`, `docs/invariants/INV_007.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-007`

#### Formal Specification
- **Clause A (Private Isolation):** Private windows never leak visited URLs/titles into `history.json`, search queries into `recent_searches.json`, closed tabs into `closed_tabs.json`, or blocked trackers into `privacy_stats.json`.
- **Clause B (Reading List Consistency & Dedup):** Opening an unread `ReadingListItem` from `ReadingListView` or `StartPageView` consistently marks `isRead = true`; `addToReadingList` deduplicates canonical URL variants.

#### Holding Clauses & Counterexample Witnesses (`INV_007.swift`)
- **Holding on core `AppState` (16 randomized trials):** `didUpdateNavigationState`, `navigate`, `closeTab`, `reopenClosedTab`, and M2b's `didBlockTracker` guard for registered private handles and single-private-window fallback do not leak.
- **Counterexamples reproduced:**
  1. **A1 (Address bar suggestion commit/click):** Pressing a suggestion in `SafariSearchSuggestionsOverlay` inside a private window calls `recordRecentSearch(item.title)` without checking `!windowState.isPrivate`, leaking `'inv007PrivateSearchLeak'` to `recent_searches.json`.
  2. **A2 (Late `didBlockTracker` after private window close):** With a normal window open, closing a private window removes its handles from `handleToLocation`; a late `didBlockTracker` bypasses the `windows.count == 1 && windows[0].isPrivate` check and leaks `pageHost='private-late-leak.example'` into `privacy_stats.json`.
  3. **B1 (UI Read-state divergence):** AX-pressing an unread `ReadingListItem` in `ReadingListView` sets `isRead = true`, whereas AX-pressing the same item in `StartPageReadingListCard` leaves `isRead = false`.
  4. **B2 (Exact-string Reading List dedup):** `addToReadingList` inserts `4` entries for `"https://example.com/article"`, `.../article/`, `https://Example.com/article`, and `.../article#section`.

---

### INV-008: C ABI Pointer, `Unmanaged` Context & Callback Lifetime Safety

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xa484536c3c2b11a2`, `33.22 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/NativeChromiumABI/SafariumChromeABI.h` (`121–140`, `292–294`, `353`)
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`44–53`, `69–73`, `116–130`, `146–191`, `239–260`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`407–454`, `580–630`)
  - `chromium/patches/safarium/safarium-chrome-bridge-sources.patch` (`377`, `661`, `1099`, `1255–1269`, `1514–1518`, `1672–1748`, `2377`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_008.swift`, `docs/invariants/INV_008.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-008`

#### Formal Specification
1. Every `Unmanaged.passRetained(box)` is balanced by at most and eventually one `takeRetainedValue()` on `@MainActor` (zero leaks, zero double-free/UAF).
2. `SafariumUIEntryPoint` validates ABI version/size, flushes persistence on termination, and never crashes (`self!`) if closures invoke post-shutdown.
3. Chromium's C++ host invokes `ui_api_.on_shutdown` during exit so controller teardown and `adapter.shutdown()` execute.

#### Holding Clauses & Counterexample Witness (`INV_008_Counterexample`)
- **Swift-side fixes HOLD:** `M3a` `CallbackBox<T>` token tracking (`activeCallbackTokens`/`ownedCallbackTokens`) cleans up on completion, `destroyTab`, `unregisterHostTab`, and `shutdown()`, ignoring late stale callbacks; `M3b-app` fixes `onOpenNewWindow` `[weak self, weak state]` (no `self!` trap post-dealloc) and `willTerminateNotification -> PersistenceManager.shared.flushSync()`.
- **C++ Teardown Counterexample (VIOLATED):** `SafariumChromeBridgeImpl::Get()` uses `static base::NoDestructor<SafariumChromeBridgeImpl> instance;`, making `~SafariumChromeBridgeImpl()` (line `1517`, the sole `ui_api_.on_shutdown` call site) unreachable dead code, while `clear_browsing_data`, `fetch_url`, and `capture_snapshot` (`CopyFromSurface`) do not invoke callbacks on teardown. Driving `SafariumUIEntryPoint` + `NSApplication.willTerminateNotification` without `on_shutdown` leaves `SafariumNativeUIController` alive (`alive == true`) and leaks `pendingCallbackCount == 2` `CallbackBox<T>` sentinels.

---

### INV-009: C ABI Version & `struct_size` Compatibility Check

- **Outcome:** `PROVEN` (`[swift]`, `trials_run=100`, `seed=0x727a200f0743cac1`, `41.85 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/NativeChromiumABI/SafariumChromeABI.h`
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`92–93`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`591–631`)
  - `chromium/patches/safarium/safarium-chrome-bridge-sources.patch` (`20–389`, `1465–1467`, `1774–1778`)
- **Artifacts:** `Tests/Invariants/proofs/INV_009.swift`, `docs/invariants/INV_009.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-009`

#### Formal Specification
With $V = \text{SAFARIUM\_ABI\_VERSION} = 1$, $S_{\text{host}} = 376$, $S_{\text{ui}} = 152$:
1. `Sources/NativeChromiumABI/SafariumChromeABI.h` and `safarium_chrome_abi.h` in `safarium-chrome-bridge-sources.patch` are byte-identical (`16,735` bytes).
2. `validateHostABI(h)` $\iff$ `h.abi_version == V && h.struct_size == S_host`; `validateUIABI(u)` $\iff$ `u.abi_version == V && u.struct_size == S_ui`; `SafariumUIEntryPoint` rejects `NULL` or invalid host ABI without mutating `outUIAPIPtr`.
3. C++ `BuildHostAPI()` sets `abi_version = V` and `struct_size = sizeof(SafariumHostAPI)`; `EnsureFrameworkLoaded()` rejects (`dlclose`) unless `entry_fn` returns `true`, `ui_api.abi_version == V`, and `ui_api.struct_size >= sizeof(SafariumUIAPI)`.

#### Proof Strategy (`Shard_INV_009`)
Resolved in the working tree (previously violated at `3e8fb53`, where both Swift and C++ ignored `struct_size`). Verified via byte-for-byte header comparison, inspection of `BuildHostAPI()`/`EnsureFrameworkLoaded()`, exhaustive `struct_size ∈ 0...(size+64)` $\times$ boundary `abi_version` sweeps against compiled `validateHostABI`, `validateUIABI`, and `SafariumUIEntryPoint`, `NULL`/non-mutation checks, and 100 `SplitMix64` trials.

---

### INV-010: Re-Entrancy Guards & Host/Swift Tab-Selection Synchronization

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xd8214bda8c4a4269`, `62.03 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`61–75`, `139–144`, `192–234`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`448–512`)
  - `Sources/Safarium/Models/AppState.swift` (`253–313`, `488–503`)
  - `chromium/patches/safarium/safarium-chrome-bridge-sources.patch` (`1154`, `1313–1366`, `1547–1560`, `2033–2127`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_010.swift`, `docs/invariants/INV_010.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-010`

#### Formal Specification
1. No host callback or `showTab` synchronously calls `hostAPI.select_tab`.
2. Consecutive same-turn `showTab(A); showTab(B)` calls coalesce to 0 sync and at most 1 async `select_tab(B)` (0 if `B` is already active).
3. `createTab` / `navigate` atomically preserve `tabs`, `handleToLocation`, navigation state, and active-tab focus across synchronous `on_tab_inserted`/`EmitTabState`/`on_tab_activated`.
4. `showTab(B); destroyTab(A)` activates `B`; `AppState.closeTab` preserves group-aware selection across synchronous `on_tab_activated`.

#### Holding Clauses & Counterexample Witnesses (`Invariant_INV_010`)
- **Holding (`M3a`):** `pendingHostTabIdByBrowser` coalesces `showTab(A); showTab(B)` to 1 async `select_tab(B)`, `isSyncingFromHost` suppresses `select_tab`, and foreground `createTab(..., select: true)` emits 0 duplicate `TabItem`s or redundant `select_tab`s.
- **Counterexamples reproduced:**
  1. **CE-1 (Pre-append callbacks & background desync):** `AppState.createTab` and Start Page `navigate` call `engine.createTab` (which hardcodes `select: true` in `create_tab`) *before* inserting into `win.tabs` and `handleToLocation`, causing `on_tab_activated` misses (`missesDuringTab1=1`), dropped `EmitTabState` (`droppedNavTab1=1`), and background `createTab(..., select: false)` leaving Swift active on `tab1` while Chromium activates `tab2HostId=201`.
  2. **CE-2 (`showTab(B); destroyTab(A)` wipes pending):** `destroyTab(A)` clears `activeHostTabIdByBrowser[bId]`, triggering its `didSet` to delete `pendingHostTabIdByBrowser[bId] = 303` (`selectTabCallsAfterFlush == 0`, host stays on `302`).
  3. **CE-3 (`closeTab` group steal):** Calling `engine.destroyTab` before removing `webTab1` in `AppState.closeTab` allows synchronous `on_tab_activated` (`401` in `G2`) to overwrite `selectedTabGroupId = G2` and `activeTabId = webTab2.id`, abandoning `startTabInG1` in `G1`.

---

### INV-011: `TabStripModel` Index Bounds & `SeparateFullscreenSession` Restoration

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[python]`, `trials_run=1`, `seed=0x755b4ace82f3aae0`, `1.95 ms`)
- **Subsystem & Audited Scope:**
  - `chromium/patches/safarium/safarium-chrome-bridge-sources.patch` (`EnsureSafariumCustomFullscreenMethods` `1070–1081`, `LaunchSeparateFullscreenPopup`/`RestoreSeparateFullscreen` `2017–2149`, `OnTabStripModelChanged`/`RebindWebContents`/`UnregisterWebContents` `1313–1366`, `1862–1884`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`536–559`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_011.py`, `docs/invariants/INV_011.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-011` (or `python3 Tests/Invariants/counterexamples/INV_011.py`)

#### Formal Specification
1. `on_tab_moved` / `on_tab_removed` preserve `TabItem` identity and cleanup across `TabStripModel` $\leftrightarrow$ `win.tabs`.
2. `RestoreSeparateFullscreen` restores `video_wc` without destroying it or leaving dangling `raw_ptr`s even if the placeholder tab was closed.
3. `EnsureSafariumCustomFullscreenMethods` installs the 4 AppKit custom fullscreen animation selectors on every distinct popup `NSWindowDelegate` runtime `Class`.

#### Counterexample Witnesses (`INV_011.py`)
1. **CE-1 (`dispatch_once` trap via real `libobjc.A.dylib`):** Process-global `static dispatch_once_t` installs all 4 selectors on `cls_a`, skips `cls_b` (`0/4` selectors installed), and discards `class_addMethod == NO` on `cls_c`.
2. **CE-2 (`RestoreSeparateFullscreen` drops `video_wc`):** Placeholder has `observe = false` (`RebindWebContents(..., observe=false)`); closing the placeholder leaves dangling `raw_ptr`s in `web_contents_by_tab_id_[2]`; on popup exit, `ph_idx == TabStripModel::kNoTab` hits no `else` fallback, so local `std::unique_ptr<content::WebContents> video_wc` leaves scope and destroys `video_wc` (`alive=False`).
3. **CE-3 (`onTabMoved` index desync):** `onTabMoved` ignores `tabId` and indexes `win.tabs[fromIndex]`; both Start Page (`engineHandle == nil`) and `afterTabId` vs `insert_index: -1` desynchronize order (`StartPage`: Chromium `[12, 11]` vs Swift `[11, 12]`; `afterTabId`: Chromium `[12, 10, 11]` vs Swift `[11, 10, 12]`). `onTabRemoved` also skips `thumbnailCaptureTasks` cancellation and `recentlyClosedTabs`.

---

### INV-012: Legacy `CEFBridgeEngine` Lifecycle, Threading & `TabRecord` Matching

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[python]`, `trials_run=1`, `seed=0x55a9691bf789715f`, `48.08 ms`)
- **Subsystem & Audited Scope:** Baseline commit `3e8fb53` (`Sources/CEFBridge/CEFBridgeEngine.mm`, `Sources/Safarium/Engine/CEFEngineAdapter.swift`, `Sources/Safarium/Models/AppState.swift`); legacy CEF files removed in R2 (`NativeChromiumEngineAdapter` active at working tree).
- **Artifacts:** `Tests/Invariants/counterexamples/INV_012.py`, `docs/invariants/INV_012.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-012` (or `python3 Tests/Invariants/counterexamples/INV_012.py`)

#### Formal Specification
1. 1-to-1 `TabRecord` binding on `OnAfterCreated` even if a preceding tab is destroyed before `OnAfterCreated` runs.
2. All `CefRegistration`/`CefBrowser` references reach refcount `0` strictly before `CefShutdown()` / `cef_unload_library()`.
3. `handle(for: tabId)` never resurrects closed handles or leaks private tracker events.

#### R2 Status & Counterexample Witnesses (`INV_012.py`)
- **R2 Elimination (HOLDS in working tree):** All 7 legacy CEF files (`CEFBridgeEngine.mm`, `CEFBridge.h`, `SafariumHelperMain.mm`, `CEFEngineAdapter.swift`, `SafariumApp.swift`, `Scripts/build.sh`, `Resources/Helper-Info.plist`) are deleted; `NativeChromiumEngineAdapter.handle(forTabId:)` uses pure dictionary lookup.
- **Baseline `3e8fb53` Counterexamples reproduced:**
  1. **CE1 (`TabRecord` cross-binding):** `destroyTabWithId("tab-CK7hnM5I")` before `OnAfterCreated` erases the record, causing `OnAfterCreated` to bind its `CefBrowser` via fallback loop to `"tab-ztkfM7z3"` and orphan `browser_id=2`.
  2. **CE2 (`SnapshotDevToolsObserver` 3.0s `dispatch_after`):** `shutdown()` at `2.04s < 3.0s` pumps only `0.15s` and calls `CefShutdown()`/`cef_unload_library()` with `live_regs_at_CefShutdown=1`, releasing `registration_` after unload.
  3. **CE3 (Handle resurrection):** `CEFEngineAdapter.handle(for:)` synthesizes `BrowserTabHandle(id: uuid)` for destroyed private tab `85110375-...`, leaking private `pageHost` into `privacyStats`.

---

### INV-013: Fullscreen State Machine & Viewport Reveal Synchronization

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x6c04c6ab3601ca86`, `343.56 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`46–60`, `489–504`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`7–15`, `33–48`, `142–243`, `347–373`, `553–568`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`209–212`, `241–263`, `306–326`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_013.swift`, `docs/invariants/INV_013.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-013`

#### Formal Specification
1. $w.\text{isTabFullscreen} \implies w.\text{isWindowFullscreen}$.
2. $w.\text{shouldShowFullscreenToolbar} = \neg w.\text{isTabFullscreen}$ (and `true` when non-fullscreen).
3. Menu-bar reveal implies `isWindowFullscreen && !isTabFullscreen`; `+fullscreenMenuBarRevealOffset` (`30.0 pt`) shifts both SwiftUI spacer (`effectiveTopChromeHeight`) and AppKit (`computeViewportRect` / `hitTest`) in sync.
4. Separate-fullscreen sets and `separateFullscreenSnapshots` keys remain subsets of live tab IDs, with no dead fields.

#### Holding Clauses & Counterexample Witnesses (`Inv013_FullscreenStateMachineInvariants`)
- **Fixed on working tree (`M3b-app` + `M4d1`):** `+30 pt` reveal offset sync across `SafariRootWindowView` & `SafariumUIEntryPoint`; unmatched `rawTabId != 0` with `active == false` no longer clears other tabs' sets; `SafariumFullscreenStateChanged` enforces `isTabFullscreen = isFS && isTabFS`; `shouldShowFullscreenToolbar == !isTabFullscreen`.
- **Counterexamples reproduced:**
  1. **CE-1 (Unconstrained `BrowserWindowState` booleans):** Directly setting `isTabFullscreen = true` leaves `isWindowFullscreen == false`, `shouldShowFullscreenToolbar == false`, and retains `isFullscreenMenuBarRevealed == true`, `fullscreenMenuBarRevealOffset == 30.0`.
  2. **CE-2 (`AppState.closeTab` leak):** Closing a tab via `AppState.closeTab` fails to prune `separateFullscreenTabIds`, `unblurredSeparateFullscreenTabIds`, `revealViewportSeparateFullscreenTabIds`, and `separateFullscreenSnapshots`.
  3. **CE-3 (Dead state):** `BrowserWindowState.fadingOutSeparateFullscreenTabIds` remains declared at `AppState.swift:54` with zero readers/writers in `Sources/`.

---

### INV-014: Snapshot Lifecycle & Thumbnail Memory/Cancellation Safety

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x215994e20980ec65`, `68.17 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`53–56`, `177`, `197`, `242–246`, `290–304`, `573–608`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`190`, `496–500`, `550–568`)
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`115–128`, `154–158`, `219–226`, `371–376`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_014.swift`, `docs/invariants/INV_014.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-014`

#### Formal Specification
With $T_{\text{live}} = \bigcup_{w \in W} \{t.\text{id} \mid t \in w.\text{tabs}\}$:
1. `appState.tabThumbnails.keys ⊆ T_live` (no async `captureSnapshot` resurrection after close/unregister).
2. `appState.thumbnailCaptureTasks.keys ⊆ T_live`, with immediate cancellation and removal on `closeTab`, `onTabRemoved`, and `unregisterWindow`.
3. $\forall w \in W:\; w.\text{separateFullscreenSnapshots.keys} \subseteq \{t.\text{id} \mid t \in w.\text{tabs}\}$.

#### Holding Clauses & Counterexample Witnesses (`Shard_INV_014`)
- **Clause 1 (`tabThumbnails`) HOLDS across standard lifecycle:** `unregisterWindow` cancels tasks and removes thumbnails; `captureThumbnail` guards `self.windows.contains(where: { $0.tabIndex(for: tabId) != nil })`; `closeTab` and `onTabRemoved` clear `tabThumbnails`.
- **Counterexamples reproduced:**
  1. **CE-1 (`onTabRemoved` leaks `thumbnailCaptureTasks`):** `SafariumNativeUIController.onTabRemoved` clears `tabThumbnails` via `setThumbnail(nil, for:)`, then removes the tab from `win.tabs` without cancelling or removing `appState.thumbnailCaptureTasks[removedId]`. Even a subsequent `on_browser_closing` $\to$ `unregisterWindow` only loops over `windowState.tabs`, leaving the task uncancelled (`isCancelled == false`) and permanently orphaned.
  2. **CE-2 (`AppState.closeTab` leaks `separateFullscreenSnapshots`):** `closeTab` clears `tabThumbnails` and `thumbnailCaptureTasks` while leaving `win.separateFullscreenSnapshots[targetId]` and `separateFullscreenTabIds` intact.

---

### INV-015: `SafariMetrics` Compact Tab Width & Track Distribution Formula

- **Outcome:** `PROVEN` (`[swift]`, `trials_run=100`, `seed=0xb1e149ea79a08e6c`, `62.98 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Theme/SharedUIPrimitives.swift` (`CompactTabWidthMath.compute`, `32–56`)
  - `Sources/Safarium/Chrome/SafariTabBarView.swift` (`SafariCompactTabStripView`, `compactTabRow`, `78–155`)
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`SafariMetrics.TabBar`, `18–21`)
- **Artifacts:** `Tests/Invariants/proofs/INV_015.swift`, `docs/invariants/INV_015.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-015`

#### Formal Specification
For $(A, W_{\text{win}}, n, p, a_{\text{pin}}, f)$ with $E = 3.0$, $P = 38.0$, $m_{\text{reg}} = 44.0$:
1. $0 \le \text{trackWidth} \le A$ and $\text{innerWidth} = \max(0, \text{trackWidth} - 2E)$.
2. $\text{dividerCount} = \max(0, n - (2 \text{ if } e \land u > 0 \text{ else } 1))$ matching `compactTabRow`'s `insertedAddressBefore` logic.
3. For $\text{innerWidth} > 0$, `needsScroll == false` iff $P \cdot p + T(U) + 44 I + D \le \text{innerWidth}$.
4. When $\neg\text{needsScroll}$ and $\text{innerWidth} > 0$: $\text{activeAddressWidth} \ge 140$, $I > 0 \implies \text{inactiveRegularWidth} \ge 44$, and $P \cdot p + \text{activeAddressWidth} + I \cdot \text{inactiveRegularWidth} + D = \text{innerWidth}$.
5. Focusing never increases `trackWidth`, never flips `needsScroll`, never shrinks `activeAddressWidth`, and has `0 pt` jump when unfocused $\text{activeAddressWidth} \ge 340$.

#### Proof Strategy (`Shard_INV_015`)
Algebraic piecewise-linear proof across $n=0$, `needsScroll == true` (scroll-clipped `Capsule()`), $\text{innerWidth} = 0$, and $\neg\text{needsScroll} \land \text{innerWidth} > 0$ (where non-scroll inequality forces $U > 0$ and $\text{maxSafe} = U - 44 I \ge T(U) \ge 160$, ensuring $140 \le \text{activeW} \le \text{maxSafe}$ and $\text{inactiveW} \ge 44$ with exact sum conservation; resolved baseline `3e8fb53`'s `142 pt` overflow and `dividerCount` off-by-one). Verified across dense grid sweeps (`availableSpan ∈ -10...2200`, `tabCount ∈ 0...12`, fine `2.5 pt` boundary steps for all-pinned & `unpinnedCount == 2`) and 100 `SplitMix64` trials.

---

### INV-016: Traffic-Light `26.0 pt` Vertical Alignment & Fullscreen Transition Invariants

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x80517467dc01c7fb`, `172.34 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`8`, `10–12`, `33–35`)
  - `Sources/Safarium/Theme/SharedUIPrimitives.swift` (`TrafficLightLayoutHelper`, `6–27`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`53–58`, `152–157`, `217`, `251`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`110–115`, `201–242`, `355–358`)
  - `Sources/Safarium/Chrome/SafariToolbarView.swift` (`239–249`, `606–619`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_016.swift`, `docs/invariants/INV_016.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-016`

#### Formal Specification
1. Windowed browser traffic lights sit at `topDist = 26.0 ± 0.5 pt` (`midX ∈ {26, 49, 72} ± 0.5 pt`), Settings at `15.0 ± 0.5 pt` (`midX ∈ {15, 35, 55} ± 0.5 pt`), with `repositioningWindows` preventing re-entrant frame recursion.
2. During fullscreen hover (`isWindowFullscreen && !isTabFullscreen && isFullscreenMenuBarRevealed`), at most one traffic-light cluster is visible, actions target strictly the owning `NSWindow`, and buttons hide when retracted.

#### Holding Clauses & Counterexample Witnesses (`INV_016_Shard`)
- **Windowed & Settings Alignment (HOLDS):** Verified mathematically and on live `NSWindow` (`windowed_cy = 26.00 pt`, re-entrancy lock clears cleanly).
- **Fullscreen Hover Counterexamples reproduced:**
  1. **Dual traffic-light clusters:** During fullscreen hover reveal, `positionTahoeTrafficLights()` sets `hidden: false` (`btn.isHidden = false` on all 3 native `NSWindow` standard buttons) at the same time `SafariToolbarView.toolbarRow` mounts SwiftUI `FullscreenTrafficLightsView()`; retracting hover never re-hides the native buttons.
  2. **Wrong target window (`NSApp.keyWindow`):** `FullscreenTrafficLightsView` invokes `NSApp.keyWindow?.performClose(nil)` and `NSApp.keyWindow?.toggleFullScreen(nil)`, closing/toggling a secondary or Settings window (or no-oping if `keyWindow == nil`) instead of the owning `NSWindow`.

---

### INV-017: Focus-Ring Geometry & Unconditional View-Tree Stability

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xc377758584dbbb62`, `435.70 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Chrome/SafariAddressBarView.swift` (`15–44`, `90–100`, `169–177`, `203–236`)
  - `Sources/Safarium/Chrome/SafariToolbarView.swift` (`182–198`, `254–292`)
  - `Sources/Safarium/Chrome/SafariTabBarView.swift` (`84–165`)
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`14`, `23`) & `SharedUIPrimitives.swift` (`81`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_017.swift`, `docs/invariants/INV_017.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-017`

#### Formal Specification
1. Focused address-bar `3.5 pt` ring renders strictly outside `[0, W] × [0, H]` via `strokeBorder(..., lineWidth: 3.5).padding(-3.5)`.
2. `FocusAwareURLTextField` remains stably mounted without teardown/recreation across `isAddressBarFocused` toggles (`false <-> true`) and Compact `1 <-> 2` tab transitions.

#### Counterexample Witnesses (`Shard_INV_017`)
Mounted `SafariAddressBarView` and `SafariToolbarView` in offscreen `NSWindow`/`NSHostingView`:
1. **Centered stroke geometry:** `SafariAddressBarView.swift:175` uses `Capsule().stroke(SafariColors.focusRing, lineWidth: 3.5).padding(-1.75)`, placing `1.75 pt` of stroke *inside* the `515.5 × 39.5` capsule bounds (unlike `CapsuleSearchField` at `SharedUIPrimitives.swift:81`), and Compact `TabStripScrollContainer` clips `30 pt` active pills inside a `36 pt` track (`3.0 pt` per side < `3.5 pt`).
2. **Focus toggle teardown:** `centerField` branches `if windowState.isAddressBarFocused { SafariURLTextField(...) } else { Button(...) }`, destroying `FocusAwareURLTextField` on blur (`0` instances, `detached=true`) and allocating a new `ObjectIdentifier` on re-focus.
3. **`1 <-> 2` tab layout swap teardown:** With `isAddressBarFocused == true` continuously in `.compact` mode, adding a 2nd unselected tab flips `shouldCenterAddressBarInWindow` (`true -> false`), swapping `centeredNativeLayout` $\leftrightarrow$ `flowModularLayout` and replacing `tf1` (`detached=true`) with `tf2` and then `tf3` on close (`2 -> 1`).

---

### INV-018: Sidebar Inset / Width Bounds & Viewport Gutter Consistency

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x7b360332a8038b51`, `378.62 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`25–26`)
  - `Sources/Safarium/Sidebar/SafariSidebarView.swift` (`41–43`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`230`, `312`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`46`, `351`)
  - `Sources/Safarium/StartPage/StartPageView.swift` (`41–54`)
  - `Sources/Safarium/Chrome/TabOverviewView.swift` (`135–140`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_018.swift`, `docs/invariants/INV_018.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-018`

#### Formal Specification
When `isSidebarVisible == true && !isTabFullscreen`:
1. `SafariMetrics.Sidebar.minWidth <= w_sb <= SafariMetrics.Sidebar.maxWidth` is used consistently.
2. Every layout and hit-test consumer agrees on a single leading occupation $L_{\text{sb}} = i_{\text{outer}} + w_{\text{sb}} + g_{\text{lead}} = \text{totalLeadingOccupation}$ and viewport width $W - L_{\text{sb}}$.

#### Counterexample Witnesses (`INV_018.swift`)
1. **`256 pt` vs `257 pt` mismatch:** `SafariMetrics.Sidebar.totalLeadingOccupation == 256`, whereas `SafariWindowController` (`230`, `312`) and `SafariumUIEntryPoint` (`46`, `351`) compute `242 + 7 + 8 = 257 pt` (verified on mounted `CEFHostContainerNSView`: `origin.x = 257.0 pt`, `width = 1023.0 pt` at `W=1280` and `383.0 pt` at `W=640`).
2. **`StartPageView` leading inset mismatch:** At `W = 640`, `StartPageView` subtracts `outerInset = 7 pt` (`249 + 7 = 256 pt`), giving `usableW = 384 pt` (`favMinX = 276 pt`) vs. `383 pt` for the webpage viewport.
3. **`TabOverviewView` omits `8 pt` gutter:** Inside the `x = 249` pane (`width = 1031` at `W=1280`), `expandedViewportRect` returns `x = 0, width = viewportSize.width`, ignoring the `8 pt` sidebar gutter.
4. **Unused bounds:** `Sidebar.minWidth` (`200`) and `Sidebar.maxWidth` (`340`) have zero references under `Sources/Safarium/`.

---

### INV-019: `SafariumOverlayHostingView` Z-Order, `NSGlassEffectView` & Hit-Testing Invariants

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xca8ce19d26d09128`, `351.84 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`21–49`, `84–96`, `344–356`)
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`153–177`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`31–35`, `199–217`)
  - `Sources/Safarium/Models/AppState.swift` (`58–60`)
  - `Sources/Safarium/Engine/NativeChromiumEngineAdapter.swift` (`253–274`, `360–373`, `417–441`)
  - `Sources/NativeChromiumABI/SafariumChromeABI.h` (`141–153`) & `chromium/patches/safarium/safarium-chrome-bridge-sources.patch` (`160–172`, `1885–1900`, `2169–2216`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_019.swift`, `docs/invariants/INV_019.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-019`

#### Formal Specification
1. `SafariumOverlayHostingView` sits above `WebContentsViewCocoa`, `KeepUIViewOnTop` preserves attachment without `viewDidMoveToWindow()` churn, and ABI docs match implementation.
2. `SafariNSGlassHost` clears `safeAreaRegions = []` and `sizingOptions = []` with `innerHost.frame == glassView.bounds`.
3. For points $p$ in the webpage slot $R_{\text{vp}}$: $\text{hitTest}(p) == \text{nil} \iff \text{WebVisible}(W) \land \neg\text{BlockedByModalOrSheet}(W)$.

#### Holding Clauses & Counterexample Witnesses (`INV_019_Shard`)
- **Holding (`M4a` & `M3c-patches`):** Live `NSWindow` + `NSGlassEffectView` test confirms `safeAreaRegions == []`, `sizingOptions == []`, and `innerHost.frame == glassView.bounds` across `480×160 -> 640×96` resize; `KeepUIViewOnTop` uses `sortSubviewsUsingFunction:CompareSubviewsKeepTop` without `removeFromSuperviewWithoutNeedingDisplay`.
- **Counterexamples reproduced:**
  1. **C ABI Z-order doc contradiction:** `SafariumChromeABI.h:141–145` documents `"beneath WebContentsViewCocoa"`, contradicting `NSWindowAbove` + `KeepUIViewOnTop` + `SafariumOverlayHostingView`.
  2. **Pre-commit `!activeTabReady` pass-through:** Navigating a Start Page tab before URL commit sets `syncViewportVisibilityAndRect` `visible = false`, yet `SafariumOverlayHostingView.hitTest((640, 400))` returns `nil`.
  3. **Separate-fullscreen reveal hit interception:** When `revealViewportSeparateFullscreenTabIds` makes `shouldHideViewportForSeparateFullscreen == false` (`visible = true`), `hitTest((640, 400))` checks `!win.isActiveTabInSeparateFullscreen` (`false`) and intercepts hits with `NativeViewportAnchorView`.

---

### INV-020: Dark/Light Active/Inactive Contrast & Adaptive Wallpaper Color Scheme

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x6edc0824f04e6888`, `433.51 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/SettingsStore.swift` (`8–37`)
  - `Sources/Safarium/Models/ImageLuminance.swift` (`33–65`)
  - `Sources/Safarium/Theme/SafariMetrics.swift` (`78–84`)
  - `Sources/Safarium/StartPage/StartPageView.swift` (`22–34`, `48–59`, `72–73`)
  - `Sources/Safarium/Chrome/SafariToolbarView.swift` (`138–140`, `188`)
  - `Sources/Safarium/Chrome/SafariTabBarView.swift` (`15–19`, `39`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`271–276`, `293`)
  - `Sources/Safarium/Chrome/SafariAddressBarView.swift` (`298–383`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_020.swift`, `docs/invariants/INV_020.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-020`

#### Formal Specification
1. When the Start Page is active and `SafariSearchSuggestionsOverlay` is open, toolbar, tab bar, address bar, and suggestions overlay resolve under the identical $C_{\text{chrome}}(W, t)$.
2. Start Page cards (`privacyInnerFill`, `SafariColors.dyn`) respect `effectiveForegroundColorScheme`.
3. `SettingsStore.adaptiveBackgroundColorScheme` stays synchronized with system appearance changes even when a webpage tab is active and `StartPageView` is unmounted.

#### Holding Clauses & Counterexample Witnesses (`INV_020_Shard`)
- **Holding (`M4c`):** Custom-wallpaper `StartPageView.privacyInnerFill` now branches directly on `effectiveForegroundColorScheme`. (Residual caveat: `SafariColors.dyn` uses `NSColor(name: nil)` depending on `NSAppearance` rather than SwiftUI `.environment(\.colorScheme)`.)
- **Counterexamples reproduced:**
  1. **Suggestions overlay scheme mismatch:** With `.darkAqua` root appearance and a bright custom wallpaper (`adaptive = .light`), `SafariToolbarView` renders dark ink (`lum = 0.015`) under `.light`, whereas `SafariSearchSuggestionsOverlay` (mounted at `SafariRootWindowView` root `ZStack` outside toolbar `.environment(\.colorScheme, ...)`) renders bright white ink (`lum = 0.926`) under `.dark`.
  2. **Stale `adaptiveBackgroundColorScheme` on webpage:** Switching system/window appearance `.aqua -> .darkAqua` while viewing a webpage tab leaves `settingsStore.adaptiveBackgroundColorScheme == .light` (`preset = auroraMist`) because only `StartPageView` observes `@Environment(\.colorScheme)`.

---

### INV-021: TrackerBlocker Domain Boundary, Multi-Label Public Suffix & Strict RFC1918 IPv4 Filtering

- **Outcome:** `PROVEN` (`[cpp]`, `trials_run=100`, `seed=0xe881cececac4261b`, `27.80 ms`)
- **Subsystem & Audited Scope:** `Sources/CEFBridge/TrackerBlocker.h` (`1–12`), `Sources/CEFBridge/TrackerBlocker.mm` (`1–145`)
- **Artifacts:** `Tests/Invariants/proofs/INV_021.cpp`, `docs/invariants/INV_021.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-021`

#### Formal Specification
1. **Label Boundary:** `IsTrackerOrAdHost(h, p)` matches exact domains or non-empty dot-prefixed subdomains of the 156-entry `kDomainsPacked` table (`notdoubleclick.net` never matches `doubleclick.net`, and leading empty-label hosts like `.doubleclick.net` are rejected).
2. **Multi-Label PSL Isolation:** `IsSameRegistrableSite(h, p)` consults the 91-entry two-label PSL `kPslPacked` (`.com.cn`, `.co.uk`, `.com.au`, `.co.jp`, `.pe.kr`, `.plc.uk`, `.re.kr`, `.sh.cn`, etc.), blocking third-party trackers on shared multi-label suffixes while exempting same-site subresources.
3. **Strict RFC1918 / Local Filtering:** `ShouldUpgradeToHTTPS(u, out)` isolates authority hosts via `ExtractHostView` (using the last `'@'` for `userinfo@` and requiring `']'` on bracketed IPv6 to be followed by end-of-authority or `':'`) and exempts only empty/malformed authorities (`http://`, `http://[::1]evil.com/`), `localhost`, `*.localhost`, `*.local`, `::1`, `[::1]`, `0.0.0.0`, `127.0.0.0/8`, `10.0.0.0/8`, `172.16.0.0/12`, and `192.168.0.0/16`, parsed strictly via `ParseIPv4` (no prefix spoofing like `172.16evil.com` or `10.evil.com`).

#### Proof Strategy (`INV_021.cpp`)
Compile-time open-addressed hash tables `kTrackerTable` ($N=512$, 156 entries, $\ge 5$ chars) and `kPslTable` ($N=256$, 91 entries, $\ge 5$ chars, load factor $\approx 0.355$) guarantee bounded in-bounds `QuickHash` and terminating linear probes; `ContainsTrackerSuffix` walks right-to-left dot boundaries and rejects leading empty labels (`".doubleclick.net"`); `RegistrableDomain` guards `d2 == 0` against `size_t` underflow (`".com.cn"`) and advances one extra label on PSL matches; `ExtractHostView` strips `userinfo@` at the last `'@'` (`"http://a@b@localhost/"` -> `"localhost"`) and yields `{}` for malformed bracketed IPv6 (`"http://[::1]evil.com/"`); `ParseIPv4` enforces exact 4-octet `0...255` consumption (`i == n`). Verified directly against compiled `TrackerBlocker.mm` (`-std=c++17 -O2 -Wall -Wextra`) across all 156 domains, all 91 PSL suffixes, leading-dot/authority edge cases (`".doubleclick.net"`, `".com.cn"`, `"http://[::1]evil.com/"`, `"http://a@b@localhost/"`), 196,608 `(a,b)` `/16` probes, exhaustive `192.168.0.0/16` (65,536), exhaustive `172.15..32` boundary (18,432), spoofed domains, and 100 `SplitMix64` trials (remediating baseline `3e8fb53` failures).

---

### INV-022: Legacy CEF Helper Bundle & `CefMainArgs` Lifetime Invariants

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[python]`, `trials_run=1`, `seed=0xda8b91a1ed094fae`, `59.40 ms`)
- **Subsystem & Audited Scope:** Baseline commit `3e8fb53` (`Sources/CEFBridge/SafariumHelperMain.mm`, `Sources/CEFBridge/CEFBridgeEngine.mm`, `Scripts/build.sh`, `Resources/Helper-Info.plist`); deleted in R2 working tree.
- **Artifacts:** `Tests/Invariants/counterexamples/INV_022.py`, `docs/invariants/INV_022.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-022` (or `python3 Tests/Invariants/counterexamples/INV_022.py`)

#### Formal Specification
1. Every `char *` inside `CefMainArgs(argc, argv)` stays non-dangling throughout `CefInitialize(...)`.
2. Both `.app` and non-bundled CLI/test runs locate `Chromium Embedded Framework.framework` and the 5 Helper `.app` bundles without machine-specific paths.

#### Proof & Counterexample Witnesses (`INV_022.py`)
- **`CefMainArgs` Lifetime (HOLDS in `3e8fb53`):** `argStrings.reserve(args.count)` prevents buffer reallocation and `argStrings`/`argv` live on stack across synchronous `CefInitialize(...)`.
- **R2 Status:** Legacy CEF files and `Scripts/build.sh` are deleted in the working tree (`repo_build_sh_exists=False`).
- **Baseline `3e8fb53` Counterexamples reproduced:**
  1. Hardcoded fallback `@"/Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/current/Release/..."` fails (`NSError 1001`) on clean hosts without `/Applications/Safarium.app`.
  2. `browser_subprocess_path`, `main_bundle_path`, and `framework_dir_path` are populated only when `[bundlePath hasSuffix:@".app"]`, leaving `browser_subprocess_path == nil` for non-`.app` test executables.

---

### INV-023: `vdesktop_ctl.py` Session Isolation & Window/Coordinate Synchronization

- **Outcome:** `PROVEN + COUNTEREXAMPLE_VERIFIED` (`[python]`, 3 checks: 2 `PROVEN` (`trials_run=64`, `trials_run=100`, `seed=0x3e710da725d1f385`), 1 `COUNTEREXAMPLE_VERIFIED` (`trials_run=1`, `seed=0x56d2aa1bed4df3a7`))
- **Subsystem & Audited Scope:**
  - `Scripts/vdesktop_ctl.py` (`VUSER="safaritest"`, `MILO_UID=501`, `findAXWindow` `77–104`, `raiseAndMove` `143–149`, `activate`/`move-pt`/`scroll-pt`/`click-pt` `176–251`, `get_vuser_uid` `308–312`, `sync_safari_to_safarium` `641–691`)
  - `Scripts/cleanup_vdesktop.sh` (`9–19`)
  - `Sources/Safarium/Models/AppState.swift` (`155–161`) & `PersistenceManager.swift` (`55–86`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_023.py`, `docs/invariants/INV_023.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-023` (or `python3 Tests/Invariants/counterexamples/INV_023.py`)

#### Formal Specification
1. All vdesktop operations target `safaritest` and abort before any subprocess call if `uid == 501` (`MILO_UID`) or missing (`cleanup_vdesktop.sh` also requires `uid >= 502`).
2. `move-pt`, `scroll-pt`, and `click-pt` raise the target window via `kAXRaiseAction` before posting `CGEvent`s, and `findAXWindow(..., targetWid:)` disambiguates equal-sized same-title windows.
3. `sync_safari_to_safarium` never overwrites `safaritest` JSON files while a live `Safarium` process holds un-reloaded `AppState`.

#### Proven Guards & Counterexample Witness (`INV_023.py`)
1. **`uid != 501` Guard (`PROVEN`, 64 trials, `39.72 ms`):** `get_vuser_uid()` aborts on `uid == 501` or `KeyError` before `sudo`/`launchctl`/`pkill`; `cleanup_vdesktop.sh` checks `VUID == 501 || VUID < 502`.
2. **`move-pt`/`scroll-pt` `kAXRaiseAction` & `findAXWindow` Ordinal Matching (`PROVEN`, 100 trials, `446.22 ms`):** Both `move-pt` and `scroll-pt` route through `raiseAndMove` (`kAXRaiseAction` + `mouseMoved`), `SWIFT_HELPER_SOURCE` passes `swiftc -typecheck`, and `findAXWindow` uses front-to-back CGWindowList ordinal `ord` among matching windows when `targetWid > 0`.
3. **`safari-sync` Overwrite Race (`COUNTEREXAMPLE_VERIFIED`, `7.87 ms`):** `sync_safari_to_safarium` writes `bookmarks.json`, `reading_list.json`, `tab_groups.json`, and `privacy_stats.json` via non-atomic `tee` without any `pgrep`/`NSRunningApplication` liveness check; subsequent `AppState` `didSet -> persistence.save` in a live `Safarium` process clobbers synced bookmarks (`['Stale Live Bookmark', 'New Tab Bookmark']`) and restores stale `tab_groups` (`1`) and `privacy_stats` (`8`).

---

### INV-024: Build Script Partitioning & Chromium Patch Hook Wiring

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[python]`, `trials_run=1`, `seed=0x8dca8c459f924ce4`, `119.19 ms`)
- **Subsystem & Audited Scope:**
  - `Scripts/build_native_ui_framework.sh` (`1–113`)
  - `chromium/patches/series`, `chromium/patches/safarium/safarium-chrome-bridge-sources.patch`, `chromium/patches/safarium/safarium-chrome-hooks.patch`
- **Artifacts:** `Tests/Invariants/counterexamples/INV_024.py`, `docs/invariants/INV_024.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-024` (or `python3 Tests/Invariants/counterexamples/INV_024.py`)

#### Formal Specification
1. `Scripts/build_native_ui_framework.sh` resolves root/arch portably, excludes legacy CEF Swift files, and builds all active native Swift files under `-DSAFARIUM_NATIVE_FRAMEWORK`; `Scripts/build.sh` is removed.
2. `chromium/patches/series` orders bridge sources before hooks and passes `git apply --check`; all declared bridge/hook functions have call sites in `//chrome`, and `BrowserViewLayoutImpl` computes `dialog_top_` dynamically even when the viewport is hidden.

#### Holding Clauses & Counterexample Witnesses (`INV_024.py`)
- **Holding:** `Scripts/build.sh` is deleted; `build_native_ui_framework.sh` passes `bash -n`, builds 33 active native Swift files excluding `SafariumApp.swift` and `CEFEngineAdapter.swift`; both patches pass `git apply --check`.
- **Counterexamples reproduced:**
  1. **3 declared hooks have 0 call sites in `chromium/patches/`:** `safarium::TrySafariumSeparateTabFullscreen`, `SafariumChromeBridge::OnFullscreenStateChanged`, and `SafariumChromeBridge::FocusLocationBar`.
  2. **Hardcoded `dialog_top_ = 52;`:** `browser_view_layout_impl.cc` (`safarium-chrome-hooks.patch:165`) hardcodes `dialog_top_ = 52;` whenever `!viewport_visible || viewport_rect.IsEmpty()`, ignoring Separate Tab Bar (`90 pt`), Find Bar, or Fullscreen Reveal.
  3. **Shared `1×1` `extension_anchor_view_`:** `BrowserEntry` (`bridge_patch:1282, 2233`) mutates a single shared `1×1` anchor view in place for all `extension_id` popups.

---

### INV-025: Autocomplete Prefix Highlighting Grapheme Safety

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xb4270d20d927e04d`, `1032.58 ms`)
- **Subsystem & Audited Scope:** `Sources/Safarium/Chrome/SafariAddressBarView.swift` (`SafariSearchSuggestionsOverlay.formattedTitleText(_:query:isSelected:)`, `389–398`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_025.swift`, `docs/invariants/INV_025.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-025`

#### Formal Specification
When `!isSelected && !trimmed.isEmpty`, prefix matching must match `title.range(of: trimmed, options: [.caseInsensitive, .anchored])`, splitting at the matched upper bound on an Extended Grapheme Cluster boundary (`Character`) rather than `title.lowercased().hasPrefix(trimmed.lowercased())` with `offsetBy: trimmed.count`.

#### Counterexample Witnesses (`INV_025.swift`)
In Swift/Foundation, `"ß".lowercased() == "ß"` (not `"ss"`), so `formattedTitleText` does not crash or split mid-scalar on `"ß"`, but drops highlighting completely whenever Unicode case-folding changes representation or length:
- `("ßab", "SS")`, `("ßab", "ss")`, `("SSab", "ß")`, `("Straße1", "STRASSE")`, `("ﬁle", "FI")`, `("ﬃce", "FFI")`, `("ﬀect", "FF")`, and `("ᾈab", "ἀι")` all fail `lowercased().hasPrefix(...)` (`split=false`) on `HEAD`, diverging from the `range(of: [.caseInsensitive, .anchored])` oracle (verified both directly and on compiled `SafariSearchSuggestionsOverlay` across 6 Unicode cases).

---

### INV-026: `TabOverviewView` Hero Lifecycle & Grid Column Edge Case

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0x09baa407815dc5ca`, `1586.19 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Chrome/TabOverviewView.swift` (`3–23`, `98`, `123`, `155–174`)
  - `Sources/Safarium/Models/AppState.swift` (`267`)
  - `Sources/Safarium/Chrome/SafariToolbarView.swift` (`442`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`310–314`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_026.swift`, `docs/invariants/INV_026.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-026`

#### Formal Specification
For `viewportSize = (W, H)` and $N = \text{filteredTabs.count} + (\text{searchText.isEmpty} ? 1 : 0)$:
1. $1 \le \text{columns}(W, N) \le N$ (in particular $N=1 \implies \text{columns}=1$, centered around $W/2$).
2. $\text{totalGridW} = \text{columns} \cdot \text{cardWidth} + (\text{columns} - 1) \cdot \text{spacing} \le W$ and `gridStartX >= 0`.
3. Delayed hero exit timers (`0.29s`/`0.28s`/`0.16s`/`0.14s`) neither cancel the hero exit synchronously via `appState.selectTab` nor close a reopened overview session (generation-token guarded).

#### Counterexample Witnesses (`Shard_INV_026`)
Verified against mounted `TabOverviewView`:
1. **Narrow viewport `(384, 440)` overflow (`totalItems = 4`):** `columns = 2`, `cardW = max(220, 132) = 220 pt`, `totalGridW = 459 > 384`, `gridStartX = -38` (`maxX = 594 pt > 384 pt`, `scrollW = 728 pt`).
2. **`totalItems == 1` forces `columns == 2`:** At `(1040, 760)` with `visibleTabs == []` (`totalItems = 1`), `columns = max(1, min(2, 2)) = 2`, placing the sole `newTabCard` at `midX = 289 pt` vs. center `520 pt` (`231 pt` off-center).
3. **Hero close timer race:** `selectTabWithHero` calls `appState.selectTab` synchronously (immediately setting `isTabOverviewVisible = false`), and schedules an un-tokenized `0.29s` `asyncAfter` that clobbers a reopened overview (`reopenedBefore0.29s=true`, `clobberedAt0.38s=true`).

---

### INV-027: `addressBarAnchorRect` & `suggestionsDropdownFrame` Coordinate & Dismiss Invariant

- **Outcome:** `COUNTEREXAMPLE_VERIFIED` (`[swift]`, `trials_run=1`, `seed=0xa0b4963c45ebbd23`, `405.05 ms`)
- **Subsystem & Audited Scope:**
  - `Sources/Safarium/Models/AppState.swift` (`AddressBarAnchorState`, `7–13`, `28`, `34–35`)
  - `Sources/Safarium/Chrome/SafariAddressBarView.swift` (`7–13`, `153`, `307–335`)
  - `Sources/Safarium/Chrome/SafariToolbarView.swift` (`175–191`, `254`)
  - `Sources/Safarium/Chrome/SafariTabBarView.swift` (`79–118`)
  - `Sources/Safarium/Chrome/SafariWindowController.swift` (`68`, `82–116`)
  - `Sources/Safarium/App/SafariumUIEntryPoint.swift` (`47`, `63`, `92–97`, `251–263`, `343`, `447–448`)
- **Artifacts:** `Tests/Invariants/counterexamples/INV_027.swift`, `docs/invariants/INV_027.md`
- **Verify Independently:** `python3 Tests/Runners/run_invariants.py --filter INV-027`

#### Formal Specification
1. Clicking outside `FocusAwareURLTextField` / mounted pill / active `suggestionsDropdownFrame` dismisses `win.isAddressBarFocused` even when `addressBarAnchorRect` is `.zero` or $\le 10\text{ pt}$.
2. `win.addressBarAnchorRect` reflects only the currently mounted `SafariAddressBarView` and resets to `.zero` on unmount/disappear without retaining stale frames across `1 <-> 2` Compact layout swaps.

#### Counterexample Witnesses (`Shard_INV_027`)
Verified against `AppState`, `BrowserWindowState`, and `SafariWindowController`:
1. **Zero/degenerate anchor blocks dismissal:** Both `SafariWindowController.init` and `onTabInserted` set `isAddressBarFocused = true` while `addressBarAnchorRect == .zero`; both dismiss monitors guard `anchor.width > 10 && anchor.height > 10`, leaving `isAddressBarFocused == true` after clicking `(640.0, 600.0)` (and likewise for a `10 pt`-wide rect).
2. **`1 -> 2` tab swap & ghost pill block:** Creating a 2nd tab in `.compact` mode shrinks the active pill to `<= 340 pt`, yet `addressBarAnchorRect` retains the stale `506 pt` centered frame `(387, 11, 506, 30)`, mispositioning `SafariSearchSuggestionsOverlay` (`(495.38, 49, 652, 163.5)`). Furthermore, `AddressBarAnchorState.updateIfNeeded` ignores `.zero` and `SafariAddressBarView` lacks `.onDisappear`, so after unmounting (e.g. `isCustomizeToolbarPresented = true`), clicks inside the stale ghost rect `(651.38, 11, 340, 30)` at `(821.38, 26)` fail to dismiss focus.
