## 2026-09-22T20:08:11Z

You are explorer_remediation_13_1.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remediation_13_1.
Your parent orchestrator is teamwork_preview_orchestrator_13 (ID: 5bcbb18d-01b7-448a-aa02-9b8957255059).

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T19:21:56Z) before starting work.
2. Read the project's API Selection Hierarchy in /Users/barut/OmniBlack/AGENTS.md: Restricted SPI > Private SPI > Public API. Public AX APIs are strictly banned.
3. Update your progress.md regularly with timestamp headers.

FULL AUDIT EVIDENCE REPORT (FROM FORENSIC AUDITOR 13.1):
Read the full audit reports at:
- /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_13_1/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_13_1/audit.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_13_2/handoff.md

Summary of Violations & Issues identified by Auditor and Challenger:
1. Forbidden Public Accessibility Symbols in Sources/:
   - `OmniBridge_SetWindowSize` in `Sources/OmniBridge/include/OmniBridge.h` (lines 380, 771) and `Sources/OmniBridge/OmniBridge.c` (line 1919).
   - `AXUIElementSetAttributeValue` in `Sources/OmniBridge/OmniBridge.c` (lines 1914, 1924, 1938, 1943).
   - `kAXSizeAttribute` in `Sources/OmniBridge/OmniBridge.c` (lines 1885, 1924) and `Sources/OmniCore/LiveEventCoordinator.swift` (line 193).
2. Public AX Reliance in Token Resolution:
   - `OmniBridge_SendClientResizeMachMsg` in `Sources/OmniBridge/OmniBridge_ClientResize.c:104` calls `OmniBridge_CopyWindowAXElement(target_pid, window_id)`, which calls `AXUIElementCreateApplication` and `AXUIElementCopyAttributeValue`.
   - Challenger 13.2 demonstrated that using the standard Cocoa window element token `{0x2a, 0, 0, 0, 0, 0, 0, 0}` provides 0.112 ms fast-path performance without any public AX API calls.
3. Mach Bootstrap Port Leak:
   - `OmniBridge_LookupClientAXPort` in `Sources/OmniBridge/OmniBridge_ClientResize.c:51` calls `task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp)` and never calls `mach_port_deallocate(mach_task_self(), bp)`. Leaks 1 uref per lookup!
4. Port Cache Bypass:
   - `ClientResizePipeline.shared.resizeAsyncFireAndForget` in `Sources/OmniCore/ClientResizePipeline.swift:224-239` calls `resizeClientWindowDirect` with `MACH_PORT_NULL`, bypassing `portCache` on every steady-state layout commit.

INVESTIGATION & REMEDIATION OBJECTIVE:
1. Investigate and document exact line-by-line remediation steps for:
   - Removing all references to `OmniBridge_SetWindowSize`, `AXUIElementSetAttributeValue`, and `kAXSizeAttribute` across `Sources/OmniBridge` and `Sources/OmniCore`. (Remove legacy public AX wrappers in `OmniBridge.c/.h` and update `LiveEventCoordinator.swift` to use CGS/SkyLight bounds or clean SPI).
   - Removing `OmniBridge_CopyWindowAXElement` from `OmniBridge_ClientResize.c`, using pure Mach token formatting (direct token formatting without public AX).
   - Fixing the bootstrap port deallocation in `OmniBridge_LookupClientAXPort`.
   - Fixing `resizeAsyncFireAndForget` in `ClientResizePipeline.swift` to use cached Mach ports asynchronously.
2. Verify that following this remediation strategy will:
   - Pass `grep -rnE "(kAXSizeAttribute|AXUIElementSetAttributeValue|OmniBridge_SetWindowSize)" Sources/` with 0 matches.
   - Pass all tests in `ClientResizeBenchmarkAndStressTests` with 0 port leaks and 0 uref leaks.
   - Pass `swift build`, `swift build -c release`, and `swift test`.

OUTPUT REQUIREMENTS:
- Write your comprehensive remediation plan to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remediation_13_1/remediation_plan.md`.
- Write your handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remediation_13_1/handoff.md`.
- Send a completion message to parent when done.
