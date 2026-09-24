# Plan — teamwork_preview_orchestrator_6

## Objective
Implement borders that hug the focused window and Hyprland-style animations in OmniBlack, resolving ring clipping at straight edges, fixing animation timebase/transforms/snapping, and adding diagnostic probes.

## Strategy & Workflow
Pattern: Project Pattern with Iteration Loop.
Strict adherence to:
- AGENTS.md (Restricted > Private > Public, Swift 6 concurrency, Zero stubs, Atomic operations, Resilience).
- Dispatch-only orchestrator rules (all code and investigation done by subagents).
- Gate check: Explorer(s) -> Worker -> Reviewers (2) -> Challengers (2) -> Forensic Auditor -> Gate.

## Phases & Milestones
1. **Phase 0: Survey & Scope Mapping**
   - Spawn 3 parallel explorers to map the codebase, inspect relevant files (`OmniBridge.c`, `HardwareBorderView.swift`, `HardwareBorderWindow.swift`, `HardwareBorderManager.swift`, `DwindleLayoutEngine.swift`, `CompositorAnimationLoop.swift`, `LiveWindowManager.swift`, `PhysicsEngine.swift`, `WindowTransactionContext.swift`, `OmniConfig.swift`, etc.).
   - Synthesize findings into `PROJECT.md` with Feature Inventory and architecture contracts.

2. **Milestone M0: Diagnostic Probes & Transform Semantics Validation (R0)**
   - Implement `omniblackd --probe-primitives [--target <wid>]`
   - Encapsulate transform logic in `WindowVisualTransform` (`TransformSemantics.absolute` vs `.relativeToFrame`)
   - Resting transform mapping screen to window-local coordinates (`Translation(-frame.origin.x, -frame.origin.y)`)
   - Unit tests: `WindowVisualTransformTests`

3. **Milestone M1: Border Geometry, Hosting, Ordering & Tracking (R1)**
   - `BorderGeometry.swift` (`clearance`, `resolve`, `roundedToPhysicalPixels`)
   - `HardwareBorderView` with dedicated `rimLayer` sublayer (.continuous)
   - `HardwareBorderWindow` (NSPanel) with `surfaceFrame`, remove NSAnimationContext glide
   - `reorder()` with `SLSTransactionOrderWindow`
   - `HardwareBorderManager`: backing scale from center, color fade via `CABasicAnimation`, drive from `LiveWindowManager.onFocusChanged`, hide on fullscreen
   - `DwindleSettings.windowInset` in DwindleLayoutEngine & DwindleTree
   - `OmniBridge_CopyWindowCornerRadii` and `WindowServerEventObserver.swift` (notifications 806/807/808/1508)
   - Unit tests: `BorderGeometryTests`, `WindowServerEventObserverTests`

4. **Milestone M2: Animation Core & Compositor Pipeline (R2)**
   - `OmniBridge_HostTimeToSeconds` with cached `mach_timebase_info`
   - `AnimationCurve.swift` (spring + cubic-bezier solver, presets `.hyprlandEasy`, `.hyprlandSnappy`)
   - `PhysicsEngine` updates (alpha tracks, presented rect tracking, settle hooks, cancellation)
   - `WindowTransactionContext`: `setVisualFrame`, `setRestingFrame`, `moveWindowWithGroup`, `clearLockedBounds`
   - Eliminate snapping in `LiveWindowManager.applyLayoutToDisplay`
   - DisplayLink batching in `CompositorAnimationLoop.step` with lockstep border transform
   - Overview & popin animations (`windowsIn` 87% scale, alpha 0 -> 1)
   - `MotionPolicy` / `AnimationPolicy`
   - Unit tests: `DisplayLinkTimebaseTests`, `AnimationCurveTests`, `AnimatedLayoutCommitTests`

5. **Milestone M3: Configuration, IPC & Hot Reload (R3)**
   - `OmniConfig.swift`: `AnimationConfig`, `BorderConfig.order`, `BorderConfig.follow_window_radius`
   - Hot-reloading in `main.swift`
   - IPC socket server `get_state` animation reporting & `set_animations` command

6. **Milestone M4: Comprehensive Verification & Acceptance Suite**
   - Verify `swift build` (0 warnings, Swift 6 strict concurrency)
   - Run `swift test` ensuring 100% passing across all new and existing test suites
   - Run `omniblackd --check-env` and `omniblackd --probe-primitives`
   - Victory Audit preparation and Sentinel reporting
