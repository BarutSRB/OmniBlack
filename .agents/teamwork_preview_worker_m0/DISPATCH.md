## 2026-09-19T06:37:08Z

<USER_REQUEST>
You are teamwork_preview_worker_m0.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m0
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Carefully review the complete design specifications prepared by the 3 M0 Explorers:
- Explorer 1 (Transform Math & Types): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_1/spec.md
- Explorer 2 (CLI --probe-primitives): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_2/spec.md
- Explorer 3 (Test Suite Design): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3/spec.md

WRITE OWNERSHIP (Exclusively owned by you):
1. Sources/OmniCore/WindowVisualTransform.swift (create new file)
2. Sources/omniblackd/main.swift (update with --probe-primitives [--target <wid>])
3. Tests/OmniCoreTests/WindowVisualTransformTests.swift (create new test file)

OBJECTIVE (Milestone M0: Diagnostic Probes & Transform Semantics Validation):
1. Implement Sources/OmniCore/WindowVisualTransform.swift:
   - Encapsulate transform logic in `WindowVisualTransform` supporting `TransformSemantics` (`.absolute` default, `.relativeToFrame` fallback).
   - In `.absolute` semantics, map screen to surface coordinates ($p_{surface} = M \cdot p_{screen}$).
   - In `.absolute` semantics, resting transform must map screen origin to window-local coordinates: Translation(-frame.origin.x, -frame.origin.y), NEVER .identity.
   - Support `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)` and `restingTransform(forPhysicalRect:physicalSize:semantics:)`.
   - Support `concat(translation:scale:semantics:)` enforcing $T \times S$ multiplication order for `.absolute`.
   - Degenerate rect safety clamping (zero, negative, NaN/infinity) ensuring valid positive minimums.
   - Bidirectional coordinate conversion (`screenToSurface`, `surfaceToScreen`).
   - Swift 6 strict concurrency (`Sendable`, immutable value types).

2. Implement `omniblackd --probe-primitives [--target <wid>]` in Sources/omniblackd/main.swift:
   - Add `--probe-primitives`, `--target <wid>`, `--step-delay <ms>` to CLI arguments and usage string.
   - Claim/verify Universal Owner (`SLSSetUniversalOwner` / `omniwm_claim_universal_owner`).
   - Test on a local NSPanel (created at 500, 300, 400, 300) or on foreign window if `--target <wid>` is supplied.
   - Test `Translation(-500,-300)` and `Concat(Translation(-500,-300), Scale(2,2))` using `WindowVisualTransform` and atomic `SLSTransactionSetWindowTransform`.
   - Verify resting transform restores window coordinates.
   - Clean up test panel on exit (`defer`).
   - Output structured diagnostic report to stdout.

3. Implement Tests/OmniCoreTests/WindowVisualTransformTests.swift:
   - Full suite covering absolute semantics mapping, resting translation invariant ($tx = -500.0, ty = -300.0$), scale concatenation, degenerate rect clamping, fuzzing, and Swift 6 Sendable concurrency.

VERIFICATION REQUIRED:
- Run `swift build` and verify 0 warnings under Swift 6 strict concurrency.
- Run `swift test --filter WindowVisualTransformTests` and verify all tests pass.
- Run full `swift test` to ensure zero regressions across existing suites.
- Document build & test outputs in your handoff report.

OUTPUT:
Write your implementation report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m0/handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
</USER_REQUEST>
