## 2026-09-22T19:23:53Z
You are explorer_survey_13_3.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3.
Your parent orchestrator is teamwork_preview_orchestrator_13 (ID: 5bcbb18d-01b7-448a-aa02-9b8957255059).

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T19:21:56Z) before starting work.
2. Read the project's API Selection Hierarchy in /Users/barut/OmniBlack/AGENTS.md: Restricted SPI > Private SPI > Public API (public AX APIs are strictly banned).
3. Update your progress.md regularly with timestamp headers.
4. You are an Explorer: investigate, reverse-engineer, benchmark, and produce evidence-backed findings. DO NOT commit production code changes.

INVESTIGATION OBJECTIVE (Channel 3: WindowServer CGS Connection Event Injection & SkyLight Private Geometry):
Investigate and benchmark WindowServer CGS / SkyLight private window resizing and geometry reflow notification mechanisms:
1. In `WindowTransaction.swift:137–146`, OmniBlack currently applies `CGAffineTransform(scaleX:scaleY:)` as a hardware fallback. Why does setting window bounds via SkyLight/CGS (`SLSSetWindowBounds`, `CGSSetWindowShape`, etc.) only resize the window frame/surface on the compositor side without prompting the client app to reallocate its backing surface and reflow its subviews?
2. What event does WindowServer post to the client's `CGXConnection` when a window geometry change occurs? What is the event opcode/type (e.g. `kCGSWindowResized`, `kCGSWindowMoved`, event type 14 or similar)?
3. Can a process with Universal Owner (`com.apple.private.skylight.universal-owner`) or WindowServer connection synthesize and inject window geometry events directly into the client's CGS connection or SkyLight event stream?
4. Review the reverse-engineered Mach MIG catalogs in `docs/02_mach_ipc/mach_mig_dispatch_map.md`, `Sources/OmniBridge/include/OmniBridge_MachMIG.h`, and `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`. Are there private MIG routines (in `_CGXCGXServices_subsystem` 30000+, `_CGXCGXWindowServer_subsystem` 32000+, or `_WSXServicesRelocated_subsystem` 33000+) that tell WindowServer to inform the client of a frame change?
5. Benchmark feasibility, latency, and whether client applications (Chrome, Safari, Calendar, Commander One) actually respond to these CGS events without crashing or ignoring them.

OUTPUT REQUIREMENTS:
- Write an exhaustive technical report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3/survey.md`.
- Write your final handoff to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3/handoff.md` with: Observation, Logic Chain, Caveats, Conclusion, and Recommended Implementation Strategy.
- When finished, send a brief message to parent notifying that your report is ready.
