# Progress Log

Last visited: 2026-09-19T07:22:00Z

## Current Status
- Completed exhaustive codebase investigation of:
  - `CompositorAnimationLoop.swift` (display link lifecycle, `step()` batching, `physicalSizes`)
  - `main.swift` (CLI config, `DaemonOverviewController`, AppKit MainActor frame hook bug)
  - `LiveWindowManager.swift` (`handleWindowCreated`, `applyLayoutToDisplay`, layout snapping bug)
  - `PhysicsEngine.swift` (harmonic oscillator, lack of alpha track and settle hooks)
  - `BorderGeometry.swift` (`clearance`, `resolve`)
  - `WindowVisualTransform.swift` and `WindowTransaction.swift` (`setVisualFrame`, `setRestingFrame`)
  - Existing test harness in `Tests/OmniCoreTests/`
- Identified root cause of desynchronized border: AppKit MainActor `setFrame` dispatch per tick vs WindowServer atomic transaction.
- Designed lockstep single-`SLSTransaction` batching for target window and focused border.
- Designed on-demand display link start and 250ms idle stop.
- Designed `DaemonOverviewController` visual-only transforms eliminating `applyPhysicalFrame`.
- Designed `windowsIn` 87% scale and 0->1 alpha popin.
- Designed `MotionPolicy` 16-state truth table and system preference integration.
- Designed unit test suite `AnimatedLayoutCommitTests.swift`.
- Now authoring full architectural specification `spec.md`.
