# BRIEFING — 2026-09-21T06:40:00Z

## Mission
Audit public AXUIElement/AppKit window management APIs in OmniBlack production paths and identify exact restricted/private SPI replacements (MIG, SkyLight, MultitouchSupport) based on references and existing bridges.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: Restricted & Private SPI Parity Explorer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1
- Original parent: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Milestone: Requirement R1 (Reverse-Engineering & Restricted SPI Parity)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Adhere strictly to AGENTS.md API Selection Hierarchy: Restricted (1st) > Private (2nd) > Public (3rd / Avoid)
- Comply with Swift 6 strict concurrency
- Output thorough investigation report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/report.md and handoff.md

## Current Parent
- Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Updated: 2026-09-21T06:40:00Z

## Investigation State
- **Explored paths**: `Sources/OmniCore/` (`LiveWindowManager.swift`, `LiveEventCoordinator.swift`, `WindowTransaction.swift`, `WindowVisualTransform.swift`, `WindowServerEventObserver.swift`, `WindowServerAuthenticator.swift`, `HardwareTouchListener.swift`), `Sources/OmniBridge/` (`OmniBridge.h`, `OmniBridge.c`), `Sources/OmniUI/` (`HardwareBorderManager.swift`, `HardwareBorderWindow.swift`, `DesktopShellWindow.swift`, `StatusBarWindow.swift`), `Sources/omniblackd/main.swift`, `/Users/barut/OmniWM/Refrences/` (`yabai`, `AeroSpace`, `nehir`, `alt-tab-macos`, `Defi`), `/Users/barut/OmniBlack/docs/` (`01_windowserver`, `02_mach_ipc`).
- **Key findings**:
  1. Identified every public AXUIElement and AppKit call in production paths: `applyAXGeometry` (`OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`), `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, `NSRunningApplication.activate()`, `inspectAccessibilitySubrole`.
  2. Verified Universal Ownership mechanics (`com.apple.private.skylight.universal-owner` + `SLSSetUniversalOwner(cid)`): relaxes `CGSCurrentProcessOwnsConnectionID` gate and allows direct window movement (`SLSMoveWindow`), sizing (`SLSTransactionSetWindowLockedBounds`), and hardware transform scaling (`SLSTransactionSetWindowTransform`) across third-party windows.
  3. Identified `_SLPSSetFrontProcessWithOptions(&psn, wid, kCPSUserGenerated)` and `SLSSpaceSetFrontPSN` to replace AppKit process activation and AX raise/focus.
  4. Documented `WindowServerEventObserver` (SkyLight connection notifications 806/807/808/1508) as replacement for `LiveEventCoordinator` AXObserver.
- **Unexplored areas**: None for R1; complete coverage achieved.

## Key Decisions Made
- Produced comprehensive `report.md` detailing every public API violation, exact C/Swift prototypes for missing SkyLight SPIs, and a 4-step migration sequence for zero AX in production paths.
- Authored 5-component `handoff.md`.

## Artifact Index
- DISPATCH.md — Task assignment and requirements
- BRIEFING.md — Persistent state and working memory
- progress.md — Liveness heartbeat and milestone tracking
- report.md — Comprehensive R1 investigation report
- handoff.md — 5-component self-contained handoff report
