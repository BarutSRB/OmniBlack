# DISPATCH — 2026-09-18T11:35:00Z

## Target
`teamwork_preview_worker_m2`

## Objective
Implement Milestone 2: Live Multi-Touch Trackpad Event Ingestion via `MultitouchSupport.framework` (Requirement R3):
1. In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
   - Implement `OmniTouchContact`, `OmniTouchFrameCallback`, and `OmniTouchListener`.
   - Implement dynamic `dlopen` of `MultitouchSupport.framework/MultitouchSupport` and `dlsym` resolution of `MTDeviceCreateDefault`, `MTRegisterContactFrameCallbackWithRefcon`, `MTDeviceStart`, `MTDeviceStop`, `MTDeviceIsRunning`, `MTUnregisterContactFrameCallback`.
   - Implement stack-buffered frame conversion (zero heap allocations on driver thread).
   - Implement atomic drain synchronization in `OmniBridge_StopTouchListener`.
   - Implement mock listener and test injection `OmniBridge_InjectTouchFrameForTesting`.
2. In `Sources/OmniCore/HardwareTouchListener.swift`:
   - Implement `HardwareTouchListener` wrapping `OmniTouchListener` with `@convention(c)` trampoline.
   - Filter active contacts (`MakeTouch`, `Touching`), compute centroid $(\bar{x}, \bar{y})$ and velocity $(\bar{v}_x, \bar{v}_y)$.
   - Scale normalized deltas to typographic screen points ($450.0\text{ pt}$ travel gain).
   - Retain EMA velocity for continuous spring handoff upon liftoff.
   - Dispatch to `MultiTouchGestureEngine.touchBegan`, `touchMoved`, `touchEnded`.
   - Provide `injectTestFrame` method.
3. In `Sources/OmniCore/MultiTouchGestureEngine.swift`:
   - Wire gesture routing: 3-finger horizontal to `WorkspaceSwipeCoordinator`, 3/4-finger vertical to `OverviewLayoutEngine`.
4. In `Sources/omniblackd/main.swift`:
   - Eliminate mandatory `--simulate-gesture`. Start live `HardwareTouchListener` in normal daemon boot.
   - Retain `--simulate-gesture` as an optional flag for synthetic testing.
   - Provide graceful fallback when no trackpad is attached without crashing.
5. In `Tests/OmniCoreTests/`:
   - Author comprehensive unit, integration, and stress tests for trackpad hardware ingestion and gesture routing.
6. Verify:
   - `swift build` (0 warnings under Swift 6 strict concurrency)
   - `swift build -c release` (0 warnings)
   - `swift test` (100% pass)
   - `swift test --sanitize=address` (100% pass)

## Authoritative Documentation
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_1/c_bridge_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_2/swift_integration_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_3/daemon_and_test_plan.md`
