# Dispatch Assignment

## 2026-09-23T07:39:53Z

Refactor and fix OmniBlack's animation and compositor pipeline—remedying inverted transform math, eliminating snap-and-reverse layout transitions, resolving DisplayLink mutex deadlocks, and anchoring focus borders and gestures—to achieve seamless 120Hz animations matching OmniWM while leaving sizing (#3) untouched.

### R1. WindowVisualTransform Semantics & Test Realignment
Migrate `WindowVisualTransform.swift`, `CompositorAnimationLoop.swift`, and `LiveWindowManager.swift` from the broken `.absolute` semantics (which forces $tx = -origin.x, ty = -origin.y$) to `.relativeToFrame` ($tx = \Delta x, ty = \Delta y$), ensuring the nominal resting transform is strictly `CGAffineTransform.identity`. Update and realign all unit tests (such as `WindowVisualTransformTests.swift` and `AnimatedLayoutCommitTests.swift`) that previously asserted inverted coordinates.

### R2. Layout Transition Pipeline Refactoring (Zero Snap-and-Reverse)
Replace the 4-stage snap-and-reverse pipeline in `LiveWindowManager.swift` and `CompositorAnimationLoop.swift`. During animations, keep the physical window frame steady while driving visual translation and scaling purely via `SLSTransactionSetWindowTransform`. Upon spring settling, atomically commit final physical bounds (`setLockedBounds` / `OmniBridge_MoveWindowWithGroup`) and restore the transform to `.identity` in a single atomic transaction.

### R3. DisplayLink Concurrency & Deadlock Elimination
Eliminate the cyclic lock-inversion deadlock between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock`. Ensure 120Hz animation frames render without lock contention, thread starvation, or dropped frames (e.g., via `@MainActor` coordination or lockless snapshotting of geometry providers).

### R4. Focus Border Window Anchoring & Natural Gesture Motion
Fix `CompositorAnimationLoop.swift` so that the active focus border window correctly follows the window's visual coordinates without flying away to `(0, 0)`. Align multi-touch trackpad gesture handling so horizontal swipe deltas displace the ribbon and workspaces forward in 1:1 sync with user fingers.

*(Note: Sizing / Zero-AX issue #3 is explicitly skipped per user instructions.)*

## Acceptance Criteria
### Geometric & Mathematical Correctness
- [ ] Nominal resting transform for windows at rest is strictly `CGAffineTransform.identity`.
- [ ] During window opening, closing, and tiling transitions, windows interpolate smoothly forward toward their target bounds with zero snaps to `(0, 0)` or backwards slides.
- [ ] Focus border window remains continuously centered and anchored around the target window throughout animations.
- [ ] Trackpad gesture swipes displace the Niri ribbon and workspaces in the natural finger direction.

### Concurrency & Thread Safety
- [ ] Zero deadlocks between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock` under concurrent window creation, destruction, and rapid display link ticks.
- [ ] Animation ticks execute without frame-dropping lock contention.

### Quality & Strict Concurrency Verification
- [ ] `swift build` and `swift build -c release` compile with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
- [ ] 100% test pass rate across all unit and integration test suites with `swift test`.
