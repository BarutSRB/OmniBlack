# Dispatch Assignment: teamwork_preview_worker_m6

**Assigned Role**: E2E Verification & Release Build Worker
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6/`
**Project Root**: `/Users/barut/OmniBlack`

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Context & Inputs
Read the following authoritative documents:
- Authoritative User Request: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z)
- Project Scope: `/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_2/PROJECT.md`
- Explorer M6.1 Report (Test Suite & ASan): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_1/handoff.md` and `test_catalog_and_plan.md`
- Explorer M6.2 Report (Release Build & Flags): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_2/handoff.md` and `release_and_packaging_plan.md`
- Explorer M6.3 Report (Zero-Stub Audit): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_3/handoff.md` and `zero_stub_audit_checklist.md`

## Your Mission
1. **Polish & Flakiness Remediation**:
   - In `scripts/build_and_sign.sh:192`: Fix the bash 3.2 empty array expansion bug where `"${BUILD_FLAGS[@]:-}"` expands to an empty string under `--debug` or `--skip-build`. Change it to pass `-c "$BUILD_CONFIG"` directly to `swift build --show-bin-path`.
   - In `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift`: In `testEmpiricalWallClockTimingProgressionCurve`, add a single warm-up spawn before timing measurements so that cold-start `posix_spawn` / `dyld` initialization of `/bin/sh` doesn't skew Attempt 1 wall-clock time under ASan or heavy CPU core contention.
2. **Execute Full Clean Builds**:
   - `swift build` (debug build with Swift 6 strict concurrency `-strict-concurrency=complete`, verify 0 warnings, 0 errors).
   - `swift build -c release -Xswiftc -warnings-as-errors` (release build with `-O`, `-whole-module-optimization`, verify 0 warnings, 0 errors).
3. **Execute Full Test Suite**:
   - `swift test` (verify 245/245 tests pass).
   - `swift test --sanitize=address` (verify memory safety under Clang AddressSanitizer, 0 errors).
4. **Execute Build & Sign Verification**:
   - `./scripts/build_and_sign.sh --release`
   - Verify codesign signature and entitlements on `.build/release/omniblackd` and `.build/release/omniblack-watchdog`.
5. **Produce Comprehensive Handoff Report**:
   - Document all verification commands, test counts (245/245), pass rates (100%), AddressSanitizer results, and binary sizes in:
     `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6/handoff.md`.
6. Send a message to parent with the summary and path.
