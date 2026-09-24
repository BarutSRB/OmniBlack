## 2026-09-19T07:20:26Z
You are teamwork_preview_worker_m2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m2
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Carefully review the complete design specifications prepared by the 3 M2 Explorers:
- Explorer 1 (HostTimeToSeconds, AnimationCurve, Tests): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_1/spec.md
- Explorer 2 (PhysicsEngine, WindowTransaction, Zero-Snap Layout): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2/spec.md
- Explorer 3 (Compositor Loop Lockstep Batching, Overview/Popin, MotionPolicy, Tests): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_3/spec.md

WRITE OWNERSHIP (Exclusively owned by you):
1. Sources/OmniBridge/include/OmniBridge.h and Sources/OmniBridge/OmniBridge.c
2. Sources/OmniCore/AnimationCurve.swift (create new file)
3. Sources/OmniCore/PhysicsEngine.swift
4. Sources/OmniCore/WindowTransaction.swift
5. Sources/OmniCore/LiveWindowManager.swift
6. Sources/OmniCore/CompositorAnimationLoop.swift
7. Sources/OmniCore/MotionPolicy.swift (create new file)
8. Sources/omniblackd/main.swift
9. Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift (create new test file)
10. Tests/OmniCoreTests/AnimationCurveTests.swift (create new test file)
11. Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift (create new test file)

OBJECTIVE (Milestone M2: Animation Core & Compositor Pipeline):
1. Implement OmniBridge_HostTimeToSeconds(uint64_t) in Sources/OmniBridge/OmniBridge.c:
   - Use cached mach_timebase_info via pthread_once to convert host ticks accurately.
   - Fix line 1428 CVDisplayLink timebase calculation in OmniBridge.c.
2. Implement Sources/OmniCore/AnimationCurve.swift:
   - enum AnimationCurve: Sendable, Equatable (.spring(SpringConfiguration), .bezier(CubicBezierConfig)).
   - CubicBezierSolver with Newton-Raphson and bisection fallback supporting overshoot.
   - SpringConfiguration with stiffness, damping, mass, dampingRatio, angularFrequency.
   - Presets: .hyprlandEasy, .hyprlandSnappy, .criticallyDamped, .missionControl.
3. Update Sources/OmniCore/PhysicsEngine.swift:
   - Add alpha spring track alongside frame tracks.
   - Add presented geometry queries: presentedRect(wid:), presentedAlpha(wid:).
   - Add thread-safe settle hooks: onSettle(wid:).
   - Add animation cancellation: cancelAnimation(wid:).
4. Update Sources/OmniCore/WindowTransaction.swift:
   - setVisualFrame(wid:visual:real:physicalSize:semantics:) without bounds locking.
   - setRestingFrame(wid:frame:physicalSize:semantics:) locking bounds and setting Translation(-origin.x, -origin.y).
   - moveWindowWithGroup(wid:delta:) and clearLockedBounds(wid:).
5. Update Sources/OmniCore/LiveWindowManager.swift:
   - Eliminate snapping in applyLayoutToDisplay:
     Pre-commit visual frame matching current position.
     Single non-blocking AX write for target frame.
     Set physics goal without committing setTile(final).
     On settle, finalize with setRestingFrame.
   - Add commitRestingGeometry() on startup and shutdown.
6. Update Sources/OmniCore/CompositorAnimationLoop.swift:
   - In step(), batch target window visual transforms and the focused border's own transform into a single SLSTransaction so ring and window move in lockstep without AppKit per-tick work.
   - Start display link on demand when animations begin, and idle-stop after ~250ms of physics settling.
7. Create Sources/OmniCore/MotionPolicy.swift & update Sources/omniblackd/main.swift:
   - MotionPolicy evaluating config, accessibilityDisplayShouldReduceMotion, Universal Owner status, and CLI --no-animations flag.
   - Refactor DaemonOverviewController to animate via setVisualFrame without calling applyPhysicalFrame.
   - Add windowsIn popin animation (87% scale, alpha 0 -> 1) in handleWindowCreated.
8. Create test suites:
   - Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift
   - Tests/OmniCoreTests/AnimationCurveTests.swift
   - Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift

VERIFICATION REQUIRED:
- Run `swift build` and verify 0 warnings under Swift 6 strict concurrency checks (.swiftLanguageMode(.v6)).
- Run `swift test --filter DisplayLinkTimebaseTests`, `swift test --filter AnimationCurveTests`, `swift test --filter AnimatedLayoutCommitTests`.
- Run full `swift test --no-parallel` to ensure zero regressions across all suites.
- Document build & test outputs in your handoff report.
