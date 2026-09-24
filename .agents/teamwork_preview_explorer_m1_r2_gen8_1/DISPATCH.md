# DISPATCH — M1 r2 Explorer 1 (OmniBridge Mutex & NaN Hardening)

## Identity
- Role: OmniBridge Hardening Explorer
- Archetype: teamwork_preview_explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_1
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Milestone Assignment & Review Feedback
Milestone M1 Iteration 2 (Restricted & Private SPI Parity).
Reviewers 1 and 2 reported:
1. `OmniBridge_GetProcessSerialNumber` in `Sources/OmniBridge/OmniBridge.c:603` lacks thread synchronization around `GetProcessForPID`.
2. `OmniBridge_CreateRegionWithRect` in `Sources/OmniBridge/OmniBridge.c:575` lacks `isnan`/`isinf` checks.
3. PID 1 assumption in `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift`.

## Task
Inspect `Sources/OmniBridge/OmniBridge.c` and formulate the exact C patch:
- Define `static pthread_mutex_t s_psn_mutex = PTHREAD_MUTEX_INITIALIZER;` and wrap `s_fn_GetProcessForPID` calls with `pthread_mutex_lock(&s_psn_mutex)` and `pthread_mutex_unlock(&s_psn_mutex)`.
- Add `#include <math.h>` if needed, and add `isnan(rect.origin.x) || isnan(rect.origin.y) || isnan(rect.size.width) || isnan(rect.size.height) || isinf(rect.origin.x) || isinf(rect.origin.y) || isinf(rect.size.width) || isinf(rect.size.height)` returning `NULL`.
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_1/report.md` and notify parent.

## 2026-09-21T07:14:04Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z), /Users/barut/OmniBlack/PROJECT.md, /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_8/GATE_STATUS.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_1/DISPATCH.md.
Formulate the exact C patch for Sources/OmniBridge/OmniBridge.c: pthread_mutex_t around GetProcessForPID and isnan/isinf checks in OmniBridge_CreateRegionWithRect.
Write report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_1/report.md and send completion message with summary.
