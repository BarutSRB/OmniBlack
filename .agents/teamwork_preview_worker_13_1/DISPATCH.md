## 2026-09-22T19:32:57Z
You are worker_13_1.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_13_1.
Your parent orchestrator is teamwork_preview_orchestrator_13 (ID: 5bcbb18d-01b7-448a-aa02-9b8957255059).

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T19:21:56Z) before starting work.
2. Read the project's API Selection Hierarchy in /Users/barut/OmniBlack/AGENTS.md: Restricted SPI > Private SPI > Public API (public AX APIs are strictly banned).
3. Read the scope and architecture in /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_13/SCOPE.md.
4. Read the 3 survey reports from the Explorers for complete technical details, Mach structures, and wire formats:
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_1/survey.md
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_2/survey.md
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3/survey.md
5. Update your progress.md regularly with timestamp headers.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

EXCLUSIVE WRITE OWNERSHIP:
You own and can modify or create:
- Sources/OmniBridge/include/OmniBridge_ClientResize.h
- Sources/OmniBridge/OmniBridge_ClientResize.c
- Sources/OmniBridge/include/OmniBridge.h
- Sources/OmniBridge/ClientResizeBridge.swift
- Sources/OmniCore/ClientResizePipeline.swift
- Sources/OmniCore/WindowTransaction.swift
- Tests/OmniCoreTests/ClientResizePipelineTests.swift
- Tests/OmniCoreTests/RestrictedSPIParityTests.swift (ensure public AX bans remain satisfied)
- Package.swift (if needed)

IMPLEMENTATION DELIVERABLES:
1. R1: Low-level C & Swift Mach MIG Implementation in OmniBridge:
   - Implement `OmniBridge_LookupClientAXPort(pid_t target_pid, mach_port_t *out_port)` using `bootstrap_look_up2` (or `bootstrap_look_up`) for `"com.apple.axserver"`.
   - Implement `OmniBridge_SendClientResizeMachMsg(...)` constructing and dispatching the raw Mach message for `_AXXMIGAccessibilityClientDefs_subsystem` (Routine 860005 `_XSetAttributeValue`, attribute `"AXSize"`, with target CGSize) as documented in Explorer 13.2 survey report. Include configurable timeout and async non-blocking modes.
   - Zero calls to public `AXUIElement` APIs (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, and `OmniBridge_SetWindowSize` remain strictly banned in `RestrictedSPIParityTests.swift`).
   - Swift bindings in `ClientResizeBridge.swift`.
2. R2: Replace Texture Squashing in OmniCore (`WindowTransaction.swift`):
   - Replace the hardware scale downscaling fallback (`CGAffineTransform(scaleX:scaleY:)` in `WindowTransaction.swift:181–195`) with native client view layout resizing.
   - During steady-state tiling, windows are tiled at true physical dimensions with crisp 1:1 vector text rendering (zero texture squashing).
   - In-flight dynamic animations (120Hz gestures) retain affine transforms for compositor frame pacing, clearing to `.identity` on settle.
3. R3: High-Performance Grouped/Atomic Resize Pipeline (`ClientResizePipeline.swift`):
   - Implement `ClientResizePipeline` as a thread-safe Swift actor / concurrent pipeline.
   - Provide async scalar and batch/grouped resizing methods that run concurrently without blocking the main compositor thread.
   - Cache resolved Mach ports with dead-name / error invalidation.
4. Comprehensive Tests & Verification:
   - Add unit and integration tests in `Tests/OmniCoreTests/ClientResizePipelineTests.swift`.
   - Verify `swift build` and `swift build -c release` pass with 0 warnings, 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
   - Verify `swift test` passes 100% of all tests (including `RestrictedSPIParityTests.swift`).
   - Validate live resizing against running target apps on the host (Chrome, Safari, Calendar, Commander One).

OUTPUT REQUIREMENTS:
- Write full implementation and test results to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_13_1/handoff.md`.
- Include commands and verification outputs.
- When finished, send a message to parent notifying that your work is complete.
