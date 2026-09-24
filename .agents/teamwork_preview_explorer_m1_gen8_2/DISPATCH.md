# DISPATCH — M1 Explorer 2 (LiveWindowManager Zero-AX Refactoring)

## Identity
- Role: LiveWindowManager SPI Explorer
- Archetype: teamwork_preview_explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Milestone Scope
Milestone M1: Restricted & Private SPI Parity (Features 1, 2, 3, 4, 5).
Read `/Users/barut/OmniBlack/PROJECT.md`, `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (§2026-09-21T06:31:06Z), and `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1/report.md`.

## Task
1. Inspect `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/WindowTransaction.swift`, and `Sources/OmniUI/HardwareBorderWindow.swift`.
2. Formulate the exact implementation plan for:
   - Eliminating `applyAXGeometry` (lines 1200–1207, 1243, 1385, 1430).
   - Using `SLSTransactionSetWindowLockedBounds` and `SLSTransactionSetWindowTransform` with `SLSMoveWindowWithGroup` for pure WindowServer movement and sizing.
   - Refactoring `activateAndFocus` (lines 1738–1743) and process activation (lines 1103–1105, 1734–1736) to use private `OmniBridge_SetFrontProcessWithOptions` with `kCPSUserGenerated` (0x200), eliminating `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, and AppKit `activate()`.
   - Refactoring `inspectAccessibilitySubrole` (lines 595–630) to rely on WindowServer level and tag inspection.
   - Removing AppKit `NSWindow.order` fallback in `HardwareBorderWindow.swift:211-217`.


## 2026-09-21T06:40:53Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/DISPATCH.md.
Formulate the exact implementation plan for Sources/OmniCore/LiveWindowManager.swift to eliminate applyAXGeometry, OmniBridge_RaiseWindow, OmniBridge_FocusWindow, and AppKit activate(), replacing them with private WindowServer and SkyLight SPIs under Universal Owner.
Write report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/report.md and send completion message with summary.
