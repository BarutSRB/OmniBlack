## 2026-09-22T13:20:40Z

You are Project Orchestrator generation 12 (teamwork_preview_orchestrator_12).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_12/

The user's authoritative request is recorded in:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (see timestamp header ## 2026-09-22T13:20:40Z).

CRITICAL DIRECTIVE FROM USER:
"Use a very large team of agents.
Reverse engineer the macOS WindowServer binary and SkyLight framework subsystems in a SIP-disabled arm64e research environment, delivering exhaustive Mach MIG dispatch maps, clean C/Swift header interfaces for OmniBlack, and executable runtime diagnostic probes."

Working directory: /Users/barut/OmniBlack
Integrity mode: development

Requirements:
1. R1. Mach MIG IPC Subsystems & Port Reverse Engineering:
   Discover, extract, and document all WindowServer Mach bootstrap ports and MIG message dispatch tables (including base message IDs, routine names, argument/reply payload structures, and server stubs) across WindowServer, SkyLight, and related subsystems (such as com.apple.dock.server and _CGSWindowServer).
2. R2. SkyLight Private Transaction & Event Subsystems:
   Reverse engineer the internal architecture of private SkyLight transaction mechanisms (SLSTransaction*), window geometry and surface transforms, layer ordering, and the universal owner / entitlement-gated event routing and spaces management pipelines.
3. R3. Actionable Catalogs & Clean Interface Bindings:
   Produce machine-readable catalogs (JSON and Markdown) detailing all discovered symbols, offsets, routines, and data structures, along with clean, compilable C and Swift interface headers ready for integration with OmniBridge under Swift 6 strict concurrency.
4. R4. Dynamic Introspection & Runtime Probing Toolchain:
   Develop and verify executable runtime inspection tools (DTrace scripts, LLDB automation scripts, and Mach message monitor probes) that run directly against the live WindowServer process in this SIP-disabled environment to trace, intercept, and validate IPC messages and display transactions.

Acceptance Criteria:
- Mach IPC catalog contains complete MIG subsystem definitions with verified routine IDs, message structures, and server handler stubs.
- SkyLight transaction pipeline, window transform math, and universal-owner entitlement checks are documented with full disassembly xrefs and parameter types.
- All generated C and Swift interface headers compile cleanly with zero errors using `clang -fsyntax-only` and `swift build`.
- Interface definitions adhere to OmniBlack's API selection hierarchy (Restricted > Private > Public) and Swift 6 strict concurrency requirements.
- At least one dynamic runtime probe (DTrace script or LLDB python harness) executes against the live WindowServer daemon and successfully records live transaction or IPC events without causing process instability.
- Cataloged MIG routine IDs and SkyLight symbols match the exported and internal addresses of the host macOS 27.2 system binaries.

Orchestrate a large team of specialists (explorers, workers, reviewers, challengers, auditors) to execute this comprehensively.
Follow strict teamwork protocols: maintain BRIEFING.md, progress.md, and GATE_STATUS.md in your working directory. Ensure all subagents follow the working directory convention under .agents/.
When all requirements and verification criteria are satisfied, report completion with your handoff.md.
