## 2026-09-22T20:12:38Z
You are worker_13_2.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_13_2.
Your parent orchestrator is teamwork_preview_orchestrator_13 (ID: 5bcbb18d-01b7-448a-aa02-9b8957255059).

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T19:21:56Z) before starting work.
2. Read the project's API Selection Hierarchy in /Users/barut/OmniBlack/AGENTS.md: Restricted SPI > Private SPI > Public API. Public AX APIs are strictly banned.
3. Read the exhaustive Remediation Plan in /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remediation_13_1/remediation_plan.md and handoff report in /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remediation_13_1/handoff.md.
4. Update your progress.md regularly with timestamp headers.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

EXCLUSIVE WRITE OWNERSHIP:
You own and can modify:
- Sources/OmniBridge/include/OmniBridge.h
- Sources/OmniBridge/include/OmniBridge_ClientResize.h
- Sources/OmniBridge/OmniBridge.c
- Sources/OmniBridge/OmniBridge_ClientResize.c
- Sources/OmniBridge/ClientResizeBridge.swift
- Sources/OmniCore/ClientResizePipeline.swift
- Sources/OmniCore/LiveEventCoordinator.swift
- Tests/OmniCoreTests/ClientResizeBenchmarkAndStressTests.swift
- Tests/OmniCoreTests/RestrictedSPIParityTests.swift

REMEDIATION TASKS (PER REMEDIATION PLAN):
1. Purge all forbidden public AX symbols from Sources/:
   - In Sources/OmniBridge/include/OmniBridge.h: remove declarations of legacy public AX wrappers (`OmniBridge_SetWindowSize`, `OmniBridge_SetWindowPosition`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, `OmniBridge_CopyWindowAXElement`) and the `#define DockBridge_SetWindowSize`.
   - In Sources/OmniBridge/OmniBridge.c: remove the definitions of those legacy public AX functions (lines ~1837–1947), leaving clean SPI code.
   - In Sources/OmniCore/LiveEventCoordinator.swift (lines ~189-201): replace `kAXPositionAttribute` and `kAXSizeAttribute` lookups with private WindowServer SPI `OmniBridge_GetWindowBounds(cid, wid, &actualBounds)`.
   - In Sources/OmniBridge/ClientResizeBridge.swift:57 and Sources/OmniBridge/include/OmniBridge_ClientResize.h:30: update comments referencing `AXUIElementSetAttributeValue`.
   - Verify `grep -rnE "(kAXSizeAttribute|AXUIElementSetAttributeValue|OmniBridge_SetWindowSize)" Sources/` returns 0 matches.
2. Pure Mach Token Formatting in OmniBridge_ClientResize.c:
   - In `OmniBridge_SendClientResizeMachMsg`: remove `OmniBridge_CopyWindowAXElement` call. Directly use standard Cocoa window element token `{0x2a, 0, 0, 0, 0, 0, 0, 0}`.
3. Fix Mach Bootstrap Port Send Right Leak in OmniBridge_ClientResize.c:
   - In `OmniBridge_LookupClientAXPort`: ensure `mach_port_deallocate(mach_task_self(), bp)` is called on ALL return paths (both error and success).
4. Port Cache Integration in ClientResizePipeline.swift:
   - In `resizeAsyncFireAndForget`: resolve the cached port asynchronously via `let port = await self.portForPID(pid)` inside the background task, passing the valid cached port to `resizeClientWindowDirect`.
5. Update and Run Tests:
   - In `Tests/OmniCoreTests/ClientResizeBenchmarkAndStressTests.swift:518`: update assertion to `#expect(directUrefLeak == 0)`.
   - In `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`: ensure the public AX audit test covers all of `Sources/` and passes.
   - Run `swift build`, `swift build -c release`, `swift test --filter ClientResizePipelineTests`, `swift test --filter RestrictedSPIParityTests`, `swift test --filter ClientResizeBenchmarkAndStressTests`, and `swift test --filter NativeClientResizeChallengerTests`.
   - Verify 0 compiler warnings, 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`), and 100% test pass rate.

OUTPUT REQUIREMENTS:
- Write full implementation and verification results to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_13_2/handoff.md`.
- Send a completion message to parent when done.
