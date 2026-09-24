# Handoff Report: Milestone M2 Architectural Exploration & Strategy
## Niri Infinite Horizontal Scrolling Ribbon Engine (Features 6, 7, 8, 9, 10, 11)

- **Author**: `teamwork_preview_explorer_m2_gen9_1`
- **Role**: Teamwork Explorer (Read-Only Codebase Exploration & Architectural Synthesis)
- **Target Milestone**: Milestone M2 (Niri Infinite Horizontal Scrolling Ribbon Engine)
- **Parent Conversation ID**: `9200cf59-708f-4c5d-b05b-8e2687eddf63`
- **Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen9_1`
- **Analysis File**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen9_1/analysis.md`

---

### 1. Observation

1. **Absence of Niri Files in `Sources/`**:
   - Inspected `Sources/OmniCore/` and `Sources/OmniBridge/`.
   - File query via `find_by_name` across `Sources/` returned 48 items, containing Dwindle layout engine, physics engine, and compositor files, but **zero** Niri implementations:
     - `Sources/OmniCore/NiriLayoutEngine.swift`: Not present.
     - `Sources/OmniCore/NiriRibbon.swift`: Not present.
     - `Sources/OmniCore/NiriColumn.swift`: Not present.
     - `Sources/OmniCore/NiriWindowNode.swift`: Not present.
     - `Sources/OmniCore/NiriAxisSolver.swift`: Not present.
     - `Sources/OmniCore/RibbonSwipeCoordinator.swift`: Not present.
   - Grep for pattern `Niri` across `/Users/barut/OmniBlack` confirmed matches only in `PROJECT.md` (Features 6–11 specification), `docs/macosspacesrev/` (documentation and architecture notes), and `docs/01_windowserver/`.

2. **Existing Layout Architecture in `LiveWindowManager.swift`**:
   - In `Sources/OmniCore/LiveWindowManager.swift:362`:
     ```swift
     public let engine: DwindleLayoutEngine
     ```
   - In `Sources/OmniCore/LiveWindowManager.swift:1308–1440` (`applyLayoutToDisplayWithSolved`):
     - Window positions are solved by `engine.solve(workspaceID:workspaceID, tilingArea:area)`.
     - Layout is applied through a **4-stage zero-snap transition pipeline**:
       - Stage 1 (`line 1352`): Pre-commits visual transform at current on-screen position via `txn.setVisualFrame(wid:visual:real:physicalSize:semantics: .absolute)`.
       - Stage 2 (`line 1388`): Applies WindowServer physical position via `applyWindowServerGeometry(wid:targetBounds:)` using `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)` and queries physical size via `OmniBridge_GetWindowBounds`.
       - Stage 3 (`line 1395`): Registers spring physics goal in `physics.animateWindow(wid:from:to:)`.
       - Stage 4 (`line 1403`): On spring settle, commits `txn.setRestingFrame(wid:frame:physicalSize:semantics: .absolute)`.
     - Zero public `AXUIElement` mutations exist in production paths.

3. **Multitouch Ingestion in `OmniBridge` and `HardwareTouchListener.swift`**:
   - In `Sources/OmniBridge/include/OmniBridge.h:380–460` and `Sources/OmniBridge/OmniBridge.c:1860–2050`:
     - Dynamically loads `/System/Library/PrivateFrameworks/MultitouchSupport.framework`.
     - Defines `OmniTouchContact` (`fingerID`, `state`, `posX`, `posY`, `velX`, `velY`, `pressure`).
     - Functions: `OmniBridge_CreateTouchListener`, `OmniBridge_CreateMockTouchListener`, `OmniBridge_StartTouchListener`, `OmniBridge_StopTouchListener`, `OmniBridge_InjectTouchFrameForTesting`.
   - In `Sources/OmniCore/HardwareTouchListener.swift:140–250`:
     - Ingests raw contact frames, gates on active contact count $\ge 3$, computes centroid coordinates and exponential moving average velocities ($\alpha = 0.7$).
   - In `Sources/OmniCore/MultiTouchGestureEngine.swift:90–145`:
     - Applies hysteresis ($10.0\,\text{pt}$) and routes vertical gestures to `overviewEngine` and horizontal gestures to `workspaceCoordinator`.

4. **Reference Implementation in `OmniWM`**:
   - Inspected `/Users/barut/OmniWM/OmniWM/Sources/OmniWM/Core/Layout/Niri/`:
     - `NiriConstraintSolver.swift:6–264`: 2-pass solver with `FixedAllocation` and `WeightedAllocation` handling minimum heights, fixed heights, and weight-based distribution.
     - `NiriLayoutEngine+ColumnConsumption.swift:9–180`: Window consumption into adjacent columns (`consumeWindow`) and column collapse.
     - `NiriLayoutEngine+ColumnExpulsion.swift:9–140`: Window expulsion into newly created adjacent columns (`expelWindow`).

5. **Build Baseline & Strict Concurrency**:
   - Executed `swift build`: Succeeded with code 0 in 0.35s.
   - Executed `swift build -c release`: Succeeded with code 0 in 17.85s.
   - Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) is strictly enforced with zero warnings and zero errors.

---

### 2. Logic Chain

1. **Requirement Mapping**:
   - `ORIGINAL_REQUEST.md` (§R2 under header `## 2026-09-22T03:40:31Z`) and `PROJECT.md` (Features 6–11) define Milestone M2:
     - Feature 6: Data structures (`ColumnWidth`, `ColumnDisplayMode`, `NiriWindowNode`, `NiriColumn`, `NiriRibbon`).
     - Feature 7: 2-pass vertical constraint solver (`NiriAxisSolver.swift`).
     - Feature 8: Layout engine with multi-workspace ribbons and viewport centering (`NiriLayoutEngine.swift`).
     - Feature 9: Dynamic column operations (`consumeWindow`, `expelWindow`, width cycling, tab toggling).
     - Feature 10: 120Hz continuous trackpad gesture scrolling with rubber-banding, momentum, and spring snapping (`RibbonSwipeCoordinator.swift`).
     - Feature 11: Multi-display ribbons with independent view offsets and migration.

2. **Integration Architecture**:
   - Because `LiveWindowManager` already has an established 4-stage zero-snap transition pipeline that calls `engine.solve(...)` and applies window geometries via `SLSTransactionSetVisualFrame` and `OmniBridge_MoveWindowWithGroup`, supporting Niri ribbon tiling simply requires:
     - Adding `niriEngine: NiriLayoutEngine` alongside `dwindleEngine: DwindleLayoutEngine`.
     - Adding `LayoutEngineType` (`.dwindle`, `.ribbon`).
     - Delegating `solve(...)` to `niriEngine` when active.
     - Retaining the exact same zero-AX WindowServer commit pipeline, ensuring zero regression of Milestone M1 guarantees.

3. **Input Pipeline Routing**:
   - `HardwareTouchListener` is already fully wired to live system trackpad frames via `OmniBridge`.
   - Routing horizontal swipes to `RibbonSwipeCoordinator` when in Niri layout mode provides 120Hz continuous 1:1 displacement, asymptotic rubber-banding, momentum projection, and spring snapping to column boundaries.

4. **Safety & Zero-Stub Compliance**:
   - By creating real, mathematical implementations for `NiriAxisSolver`, `NiriRibbon`, `NiriColumn`, `NiriLayoutEngine`, and `RibbonSwipeCoordinator` (modeled after the verified algorithms in OmniWM), no dummy stubs or placeholder values will be needed.

---

### 3. Caveats

1. **Hardware Touch Capture in Headless CI**:
   - Physical trackpad hardware is not present in headless CI environments. However, `OmniBridge_CreateMockTouchListener` and `HardwareTouchListener.injectTestFrame` provide full deterministic verification without physical hardware.
2. **Special Workspaces (Scratchpads) & Window Rules v2**:
   - These belong to Milestone M3 and M4 and are purposefully not included in the Milestone M2 scope.

---

### 4. Conclusion

Milestone M2 is thoroughly analyzed and fully scoped. The codebase is in a pristine state with clean builds in debug and release under Swift 6 strict concurrency.
The algorithmic blueprint is synthesized and documented in detail in:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen9_1/analysis.md`

All six features (Features 6, 7, 8, 9, 10, 11) have exact type definitions, mathematical formulations, integration hooks, and test plans ready for implementation.

---

### 5. Verification Method

To independently verify the exploration findings:
1. **Confirm absence of Niri files**:
   ```bash
   fd -t f Niri /Users/barut/OmniBlack/Sources/
   ```
   (Should return no matches).
2. **Inspect analysis and specifications**:
   - Read `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen9_1/analysis.md`.
   - Read `/Users/barut/OmniBlack/PROJECT.md` lines 18–23 and 53–61.
3. **Verify build baseline**:
   ```bash
   cd /Users/barut/OmniBlack && swift build && swift build -c release
   ```
   (Must build with zero errors and zero warnings).
