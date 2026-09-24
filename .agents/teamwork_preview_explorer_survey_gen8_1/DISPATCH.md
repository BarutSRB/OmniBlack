# DISPATCH — Survey Explorer 1 (Restricted & Private SPI Parity)

## Identity
- Role: Restricted & Private SPI Parity Explorer
- Archetype: teamwork_preview_explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Mission & Scope
Investigate requirement R1 of ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z) and AGENTS.md:
1. Audit current usage of `AXUIElement` / AppKit in OmniBlack (`Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/WindowTransaction.swift`, `Sources/omniblackd/`, etc.). Identify every public API call used for window movement, sizing, stacking, and space/display assignment that must be eliminated in production paths.
2. Investigate `/Users/barut/OmniWM/Refrences/AeroSpace`, `/Users/barut/OmniWM/Refrences/yabai`, `/Users/barut/OmniWM/docs`, and `/Users/barut/OmniBlack/Sources/OmniBridge` to identify the exact private and restricted macOS SPIs:
   - `com.apple.dock.server` Mach MIG routines
   - `SkyLight.framework` CGS/SLS symbols (`SLSMoveWindow`, `SLSSetWindowShape`, `SLSOrderWindow`, `SLSTransaction*`, etc.)
   - `MultitouchSupport.framework` symbols (`MTRegisterContactFrameCallback`, `MTDeviceCreateDefault`, etc.)
3. Produce a structured report at `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/report.md` with:
   - Exhaustive inventory of AXUIElement mutations in production paths to be replaced.
   - Exact C/ObjC prototypes and bridging needed in `OmniBridge.h` / `OmniBridge.c`.
   - Concrete migration path for zero public AXUIElement mutations in production paths while maintaining Swift 6 strict concurrency.

## 2026-09-21T06:33:16Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z) and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/DISPATCH.md.
Investigate requirement R1 and AGENTS.md:
1. Audit current usage of AXUIElement and AppKit across Sources/OmniCore, Sources/OmniBridge, Sources/OmniUI, and Sources/omniblackd. Identify every public API call used for window movement, sizing, stacking, and space/display assignment that must be eliminated in production paths.
2. Investigate /Users/barut/OmniWM/Refrences/AeroSpace, /Users/barut/OmniWM/Refrences/yabai, /Users/barut/OmniWM/docs, and Sources/OmniBridge to determine the exact private and restricted macOS interfaces (com.apple.dock.server Mach MIG routines, SkyLight CGS/SLS symbols, MultitouchSupport.framework).
3. Write a thorough investigation report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/report.md and send a completion message with summary.
