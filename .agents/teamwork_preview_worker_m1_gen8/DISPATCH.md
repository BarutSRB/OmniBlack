# DISPATCH — Worker M1 (Restricted & Private SPI Parity)

## Identity
- Role: Restricted SPI Parity Worker
- Archetype: teamwork_preview_worker
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen8
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Milestone Assignment
Milestone M1: Restricted & Private SPI Parity (Features 1, 2, 3, 4, 5 in `/Users/barut/OmniBlack/PROJECT.md`).

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Input Reports & Implementation Blueprints
Read these reports before implementing:
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (§2026-09-21T06:31:06Z)
2. `/Users/barut/OmniBlack/PROJECT.md`
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1/report.md` (OmniBridge dynamic symbol bindings)
4. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/report.md` (LiveWindowManager zero-AX refactoring)
5. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/report.md` & `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift` (RestrictedSPIParityTests suite)

## Exclusive File Ownership
Worker M1 exclusively owns and modifies:
- `Sources/OmniBridge/include/OmniBridge.h`
- `Sources/OmniBridge/OmniBridge.c`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/OmniCore/WindowTransaction.swift`
- `Sources/OmniUI/HardwareBorderWindow.swift`
- `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`

## Execution Tasks
1. **Sources/OmniBridge**:
   - Add dynamic symbol loading and C wrappers for:
     `OmniBridge_MoveWindow`, `OmniBridge_MoveWindowWithGroup`, `OmniBridge_SetWindowShape`, `OmniBridge_CreateRegionWithRect`, `OmniBridge_SetFrontProcessWithOptions`, `OmniBridge_GetProcessSerialNumber`, `OmniBridge_SetSpaceFrontPSN`.
   - Add atomic spy counter `OmniBridge_GetAXMutationCount()` and `OmniBridge_ResetAXMutationCount()` for test verification.
2. **Sources/OmniCore/LiveWindowManager.swift**:
   - Eliminate `applyAXGeometry` (lines 1200–1207, 1243, 1385, 1430) and replace with pure WindowServer transactions (`setLockedBounds`, `setVisualFrame`, `setRestingFrame`, `OmniBridge_MoveWindowWithGroup`).
   - Eliminate `NSRunningApplication.activate()`, `OmniBridge_RaiseWindow`, and `OmniBridge_FocusWindow`, replacing with `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` and `OmniBridge_SetSpaceFrontPSN`.
   - Replace `inspectAccessibilitySubrole` (and `AXUIElementCopyAttributeValue`) with WindowServer level and tag inspection (`OmniBridge_GetWindowLevel`).
3. **Sources/OmniUI/HardwareBorderWindow.swift**:
   - Eliminate AppKit `self.order(...)` fallback in lines 211–217, ensuring pure WindowServer `SLSTransactionOrderWindow` ordering.
4. **Tests/OmniCoreTests/RestrictedSPIParityTests.swift**:
   - Deploy and verify the 19-test test suite from `proposed_RestrictedSPIParityTests.swift`.
5. **Verification**:
   - Run `swift build` ensuring 0 errors and 0 warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
   - Run `swift build -c release` ensuring clean compilation.
   - Run `swift test` ensuring all tests pass (including `RestrictedSPIParityTests` and all existing 65 test suites).
6. Write a full 5-component handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen8/handoff.md` and notify parent.

## 2026-09-21T06:45:24Z

Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen8/DISPATCH.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Implement Milestone M1 (Restricted & Private SPI Parity):
1. Update Sources/OmniBridge/include/OmniBridge.h and Sources/OmniBridge/OmniBridge.c: add dynamic symbols and wrappers for OmniBridge_MoveWindow, OmniBridge_MoveWindowWithGroup, OmniBridge_SetWindowShape, OmniBridge_CreateRegionWithRect, OmniBridge_SetFrontProcessWithOptions, OmniBridge_GetProcessSerialNumber, OmniBridge_SetSpaceFrontPSN, and atomic spy counter OmniBridge_GetAXMutationCount.
2. Update Sources/OmniCore/LiveWindowManager.swift, WindowTransaction.swift, and Sources/OmniUI/HardwareBorderWindow.swift: eliminate applyAXGeometry, eliminate OmniBridge_RaiseWindow / FocusWindow / AppKit activate(), eliminate AXUIElementCopyAttributeValue for subroles, and eliminate AppKit order fallback. Replace with WindowServer transactions and private SPIs.
3. Deploy Tests/OmniCoreTests/RestrictedSPIParityTests.swift from /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift.
4. Run swift build (0 warnings under Swift 6 strict concurrency), swift build -c release, and swift test ensuring 100% pass across all tests.
5. Write handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen8/handoff.md and send completion message.
