# DISPATCH — teamwork_preview_orchestrator_6

## 2026-09-19T06:26:12Z

### Target
`teamwork_preview_orchestrator_6` (Project Orchestrator)

### Parent Conversation ID
`b4eecece-8487-4c83-a43c-e873514919de` (Sentinel)

### Working Directory
`/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_6`

### Mission
Implement borders that hug the focused window and Hyprland-style animations in OmniBlack, resolving ring clipping at straight edges, fixing animation timebase/transforms/snapping, and adding diagnostic probes.

### Summary of Requirements
- **R0. Diagnostic Probes & Transform Semantics Validation**:
  - `omniblackd --probe-primitives [--target <wid>]` to verify Universal Owner claims and WindowServer transform behavior.
  - Test `Translation(-500,-300)` and `Concat(Translation(-500,-300), Scale(2,2))` on test panel and foreign windows.
  - Encapsulate transform logic in `WindowVisualTransform` supporting `TransformSemantics` (`.absolute` default, `.relativeToFrame` fallback).
  - Never commit `.identity` transforms for resting windows; resting transform must map screen to window-local coordinates (`Translation(-frame.origin.x, -frame.origin.y)`).
- **R1. Border Geometry, Hosting, Ordering & Tracking**:
  - `Sources/OmniCore/BorderGeometry.swift` with `clearance(width:scale:) = ceil(w * s) / s` and `resolve(windowFrame:rimWidth:scale:)`. Provide `CGRect.roundedToPhysicalPixels(scale:)`.
  - Refactor `HardwareBorderView` to host rim on dedicated `rimLayer` sublayer with `.continuous` corner curve. Update `HardwareBorderWindow` (as `NSPanel`) to store `windowFrame` and `surfaceFrame`, positioning with `frame = surfaceFrame`. Remove `NSAnimationContext` glide.
  - Implement `reorder()` using `SLSTransactionOrderWindow` to place border below (or above based on config) target window at target's window level.
  - In `HardwareBorderManager`, backing scale from screen containing window frame center. Add color fade via `CABasicAnimation`. Remove old `CGWindowListCopyWindowInfo` polling and drive border exclusively from `LiveWindowManager.onFocusChanged`. Hide border on native fullscreen or fullscreen-in-layout.
  - In `DwindleLayoutEngine.swift` and `DwindleTree.swift`, add `windowInset: CGFloat` to `DwindleSettings` (`BorderGeometry.clearance(width, scale)`), insetting leaf rects in `solve()` (except fullscreen toggled windows).
  - Expose `OmniBridge_CopyWindowCornerRadii` via `SLSWindowIteratorGetResolvedCornerRadii` in `OmniBridge`. Create `WindowServerEventObserver.swift` subscribing to SLS notifications 806/807/808/1508 to track moves, resizes, and order changes.
- **R2. Animation Core & Compositor Pipeline**:
  - In `OmniBridge.c`, implement `OmniBridge_HostTimeToSeconds(uint64_t)` using cached `mach_timebase_info`. Drive `CompositorAnimationLoop.handleDisplayLinkTick` with `targetSeconds` and seed `lastTimestamp` properly.
  - Create `Sources/OmniCore/AnimationCurve.swift` supporting spring and cubic-bezier curves (port cubic-bezier solver). Add `SpringConfiguration` presets (`.hyprlandEasy`, `.hyprlandSnappy`). Update `PhysicsEngine` to support alpha tracks (for popin), presented rect tracking, settle hooks, and cancellation.
  - Update `WindowTransactionContext` to support `setVisualFrame(wid:visual:real:)`, `setRestingFrame(wid:frame:physical:)`, `moveWindowWithGroup`, and `clearLockedBounds`.
  - In `LiveWindowManager.applyLayoutToDisplay`, eliminate snapping: pre-commit visual frame, single AX write, set physics goal without committing `setTile(final)`. On settle, finalize with `setRestingFrame`. Add `commitRestingGeometry()` on startup and shutdown.
  - In `CompositorAnimationLoop.step`, batch window visual transforms and focused border's own transform into a single `SLSTransaction` so ring and window move in lockstep without AppKit per-tick work. Start display link on demand and idle-stop after ~250ms.
  - Refactor `DaemonOverviewController` to animate via `setVisualFrame` without calling `applyPhysicalFrame`. Add `windowsIn` popin (starting from 87% scale and alpha 0 -> 1) in `handleWindowCreated`.
  - Implement `MotionPolicy` / `AnimationPolicy` respecting config, `reduceMotion` accessibility preference, Universal Owner status, and `--no-animations` flag.
- **R3. Configuration, IPC & Hot Reload**:
  - Extend `OmniConfig.swift` with `AnimationConfig` (`[animations]`, `[animations.beziers]`, `[animations.springs]`) and update `BorderConfig` with `order` and `follow_window_radius`.
  - Support hot-reloading curves, motion policy, border order/fade, and window inset in `main.swift`. Extend IPC socket server `get_state` to report animation state and add `set_animations` command.
