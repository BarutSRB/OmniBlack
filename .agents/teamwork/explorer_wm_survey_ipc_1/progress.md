# Progress — explorer_wm_survey_ipc_1

Last visited: 2026-09-26T03:25:00Z
Status: Reverse engineered com.apple.dock.server 52 MIG routines, SLSTransaction wire engine, and WindowManager XPC interfaces. Authoring comprehensive survey_ipc_report.md.

## Progress Steps
- [x] Received dispatch and initialized BRIEFING.md and DISPATCH.md
- [x] Inspect existing documentation in `docs/02_mach_ipc/`, `docs/01_windowserver/`, `docs/macosspacesrev/`
- [x] Inspect existing C headers in `Sources/OmniBridge/include/`
- [x] Reverse engineer `com.apple.dock.server` MIG subsystem, routine IDs, request/reply wire layouts, field offsets, types, port descriptors via binary disassembly
- [x] Reverse engineer `SLSTransaction` batching protocols, commit mechanisms, synchronizations, tokens, and wire opcodes
- [x] Reverse engineer Space management and surface presentation protocols between Dock, WindowServer, and WindowManager (including WindowManager.framework AgentXPCProxyServerInterface/ClientInterface and com.apple.windowmanager.server)
- [x] Document exact C struct definitions, Mach message header layouts, complex descriptors, port passing semantics
- [x] Identify expansions needed for `docs/02_mach_ipc/` and C headers in `Sources/OmniBridge/include/`
- [ ] Write `survey_ipc_report.md`
- [ ] Write `handoff.md`
- [ ] Send completion message to parent
