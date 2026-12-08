## 2026-09-26T06:09:50Z

You are Explorer 1: WindowServer & MIG Subsystem Survey Explorer.
Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig
Project root: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (specifically section ## 2026-09-26T06:06:36Z) and /Users/barut/OmniBlack/PROJECT.md.

Objective:
Conduct a comprehensive survey of R1 (Server Architecture & MIG Subsystem Disassembly) and R6 (C/MIG Headers & Probes):
1. Reverse engineer and document the core WindowServer daemon (SkyLight.framework entry point _SLXServer and associated subsystems).
2. Decompile and catalog all Mach MIG dispatch tables across subsystems 29000, 30000, 32000, 33000, 34000, and 35000, detailing routine numbers, message structures, request/reply serialization, and audit-token / capability bitchecks (CGXConnection flags).
3. Document connection registration, session management (bootstrap_check_in / bootstrap_look_up), and server bootstrap privileges (com.apple.WindowServer.plist service ports).
4. Survey existing reverse engineering docs in docs/01_windowserver/ and docs/02_mach_ipc/, headers in Sources/OmniBridge/include/, and scripts in scripts/probes/ to identify all gaps between current repository state and the clean-room C headers and MIG .defs required for a standalone compositor replacement.

Scope boundaries:
Strictly read-only exploration and inspection. Do NOT edit codebase source files.

Deliverables:
- Write your comprehensive findings to /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/survey_report.md
- Write your handoff report to /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/handoff.md
- Send a message back to the orchestrator upon completion.
