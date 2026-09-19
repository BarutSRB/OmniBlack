# Task Assignment: teamwork_preview_reviewer_m6_r3_2

## Mission
Perform independent review of Mach port lifecycle coordination, release packaging, codesigning, and diagnostics.

## Authoritative Inputs
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md` (worker handoff)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/watchdog_port_coordination.md`

## Verification Instructions
1. Review Mach Port Teardown Lifecycle:
   - Verify that `WatchdogSupervisor.disarmMachPortMonitoring()` performs atomic snapshot-and-reset before kernel traps.
   - Verify that dead-name notifications are drained and port deallocations are deduplicated.
   - Verify that `dryRun` mode in tests prevents probing or mutating system Dock Mach ports.
2. Review Packaging & Codesign:
   - Run `./scripts/build_and_sign.sh --release` and verify all stages succeed.
   - Verify codesign verification on output binaries: `codesign --verify --deep --strict .build/out/Products/Release/omniblackd`
   - Verify entitlements: `codesign -d --entitlements :- .build/out/Products/Release/omniblackd`
3. Deliver your independent review verdict (APPROVE or REQUEST_CHANGES) in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_2/handoff.md`.
Then send a message to parent with the verdict and report path.

## 2026-09-18T13:58:23Z
You are teamwork_preview_reviewer_m6_r3_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_2/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_2/DISPATCH.md
Read the worker's handoff report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md

Your Mission — Milestone 6 Iteration 3 Review (Mach Port Teardown, Packaging & Codesign):
1. Review Mach port teardown lifecycle:
   - Verify atomic snapshot-and-reset in WatchdogSupervisor.disarmMachPortMonitoring().
   - Verify dead-name notification draining and deduplicated port cleanup.
   - Verify dryRun isolation protecting host Dock.
2. Review packaging & codesign:
   - Run ./scripts/build_and_sign.sh --release and verify all 5 stages succeed.
   - Verify codesign verification on output binaries: codesign --verify --deep --strict .build/out/Products/Release/omniblackd
   - Verify entitlements: codesign -d --entitlements :- .build/out/Products/Release/omniblackd
3. Deliver your independent review verdict (APPROVE or REQUEST_CHANGES) in:
   /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_2/handoff.md.
Then send a message to parent with the verdict and report path.
