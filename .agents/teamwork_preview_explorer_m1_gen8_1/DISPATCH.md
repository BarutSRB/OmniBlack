# DISPATCH — M1 Explorer 1 (OmniBridge Private SPI Bindings)

## Identity
- Role: OmniBridge SPI Explorer
- Archetype: teamwork_preview_explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Milestone Scope
Milestone M1: Restricted & Private SPI Parity (Features 1, 2, 3, 4, 5).
Read `/Users/barut/OmniBlack/PROJECT.md`, `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (§2026-09-21T06:31:06Z), and `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/report.md`.

## Task
1. Inspect `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`.
2. Formulate the exact implementation plan for:
   - Dynamic loading and function pointers for `_SLSMoveWindow`, `_SLSMoveWindowWithGroup`, `_SLSSetWindowShape`, `_CGSNewRegionWithRect`, `_SLPSSetFrontProcessWithOptions`, `_GetProcessForPID`.
   - C wrapper functions: `OmniBridge_MoveWindow`, `OmniBridge_MoveWindowWithGroup`, `OmniBridge_SetWindowShape`, `OmniBridge_CreateRegionWithRect`, `OmniBridge_SetFrontProcessWithOptions`, `OmniBridge_GetProcessSerialNumber`, `OmniBridge_SetSpaceFrontPSN`.
   - Thread safety, caching, and fallback semantics under Universal Owner.
3. Write findings to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1/report.md` and send completion message.

## 2026-09-21T06:40:53Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1/DISPATCH.md.
Formulate the exact implementation plan for Sources/OmniBridge (private SkyLight dynamic bindings for _SLSMoveWindow, _SLSMoveWindowWithGroup, _SLSSetWindowShape, _CGSNewRegionWithRect, _SLPSSetFrontProcessWithOptions, _GetProcessForPID).
Write report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1/report.md and send completion message with summary.
