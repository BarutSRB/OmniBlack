## 2026-09-22T11:53:28Z

<USER_REQUEST>
You are teamwork_preview_explorer_survey_11_1.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_11_1.
Project root is /Users/barut/OmniBlack.

MANDATORY: Read the authoritative user request at /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-22T11:50:23Z) before starting any work.
Also read /Users/barut/OmniBlack/PROJECT.md and reference docs in /Users/barut/OmniBlack/docs/macosspacesrev/.

Objective: Survey and technical investigation for R1: Empirical Verification & Stress Audit of Dock Replacement Subsystem.
Scope:
1. Programmatic verification and stress analysis of OmniBlack's Mach IPC responder on com.apple.dock.server (handling all 52 MIG routines, IDs 96500–96551), launchd process termination/unloading resilience, and watchdog fail-safe recovery (WatchdogSupervisor).
2. Examine implementation in Sources/OmniBridge/ (MIG server, Mach port handlers), Sources/OmniCore/ (MachIPCServer, WatchdogSupervisor, DockServiceShim), Sources/omniblackd/, and existing tests in Tests/.
3. Verify and document all operational edge cases and broken macOS system capabilities when Apple's native Dock.app is unloaded:
   - Native Cmd+Tab App Switcher
   - Spaces switching via com.apple.dock.spaces
   - Native Fullscreen transitions via com.apple.dock.fullscreen
   - Any other Mach/XPC services hosted by Dock.app
4. Detail existing test coverage, benchmark capabilities, and identify any gaps or failure modes.
5. Provide concrete implementation and verification recommendations for Milestone M6.

Deliver your detailed findings in /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_11_1/handoff.md following the Handoff Protocol (Observation, Logic Chain, Caveats, Conclusion, Verification Method).
When complete, notify parent orchestrator via send_message with a brief summary and path to your handoff.md.
</USER_REQUEST>
