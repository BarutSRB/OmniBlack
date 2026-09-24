# Progress - M2 Animation Core & Compositor Pipeline

Last visited: 2026-09-19T07:37:30Z

## Status
- [x] Review explorer specifications & existing codebase (534/534 tests passing)
- [x] 1. Implement HostTimeToSeconds & CVDisplayLink timebase fix in OmniBridge (`OmniBridge.h` and `OmniBridge.c`)
- [x] 2. Implement AnimationCurve.swift (`Sources/OmniCore/AnimationCurve.swift`) & clean `SpringConfiguration` from `PhysicsEngine.swift`
- [x] 3. Update PhysicsEngine.swift (5D `WindowPhysicsFrame` with alpha track, settle hooks, presentedRect/Alpha queries, cancelAnimation)
- [x] 4. Update WindowTransaction.swift (`setVisualFrame`, `setRestingFrame`, `moveWindowWithGroup`, `clearLockedBounds`, throwing variants)
- [x] 5. Update LiveWindowManager.swift (4-stage zero-snap in `applyLayoutToDisplay`, `applyAXGeometry`, `commitRestingGeometry`, popin in `handleWindowCreated`)
- [x] 6. Update CompositorAnimationLoop.swift (lockstep border batching in single `SLSTransaction`, on-demand display link start & 250ms idle stop)
- [x] 7. Implement MotionPolicy.swift & update omniblackd/main.swift (`DaemonOverviewController` pure visual transforms, `--no-animations` flag, motion policy integration)
- [x] 8. Implement DisplayLinkTimebaseTests.swift (11/11 tests passing)
- [x] 9. Implement AnimationCurveTests.swift (13/13 tests passing)
- [x] 10. Implement AnimatedLayoutCommitTests.swift (6/6 tests passing)
- [x] 11. Run swift build & swift test, verify 0 warnings under Swift 6 strict concurrency and 100% pass rate (564/564 tests passing)
- [x] 12. Write handoff.md and report to parent orchestrator
