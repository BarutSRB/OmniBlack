# BRIEFING — 2026-09-21T06:45:30Z

## Mission
Formulate exact implementation plan for Sources/OmniCore/LiveWindowManager.swift to eliminate applyAXGeometry, OmniBridge_RaiseWindow, OmniBridge_FocusWindow, and AppKit activate(), replacing with private WindowServer/SkyLight SPIs under Universal Owner.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: LiveWindowManager SPI Explorer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2
- Original parent: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Milestone: M1 (Restricted & Private SPI Parity)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement directly in codebase
- Swift 6 strict concurrency compliance (.swiftLanguageMode(.v6) / -strict-concurrency=complete)
- API Selection Hierarchy: Restricted (1st) > Private (2nd) > Public (3rd / fully avoid)
- Zero stub policy in production paths
- Atomic operations via SLSTransaction batching

## Current Parent
- Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Updated: not yet

## Investigation State
- **Explored paths**: Sources/OmniCore/LiveWindowManager.swift, Sources/OmniCore/WindowTransaction.swift, Sources/OmniUI/HardwareBorderWindow.swift, Sources/OmniBridge/include/OmniBridge.h, Sources/OmniBridge/OmniBridge.c, survey report, test suites (LiveWindowManagerTests, HardwareDownscaleIntegrationTests, AnimatedLayoutCommitTests).
- **Key findings**: Complete line-by-line map of all AX/AppKit violations and their private WindowServer/SkyLight replacements. Verified test callers and backward compatibility for applyPhysicalFrame. Formulated exact before/after code blocks.
- **Unexplored areas**: None for M1 scope.

## Key Decisions Made
- Replaced applyAXGeometry with applyWindowServerGeometry using OmniBridge_MoveWindowWithGroup, SLSGetWindowBounds, and SLSTransactionSetWindowLockedBounds.
- Replaced NSRunningApplication.activate(), OmniBridge_RaiseWindow, and OmniBridge_FocusWindow with activateProcessAndWindow invoking OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated) (0x200) and OmniBridge_SetSpaceFrontPSN.
- Replaced inspectAccessibilitySubrole with classifyWindowViaWindowServer inspecting OmniBridge_GetWindowLevel and SLSWindowIterator tags and parentID.
- Replaced AppKit self.order fallback in HardwareBorderWindow with atomic WindowServer transaction txn.orderWindow.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/report.md — Comprehensive implementation plan for LiveWindowManager Zero-AX Refactoring
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/handoff.md — 5-component handoff report
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/progress.md — Progress log & checklist
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/DISPATCH.md — Incoming dispatches log
