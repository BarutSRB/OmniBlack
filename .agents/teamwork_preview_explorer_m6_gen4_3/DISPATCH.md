## 2026-09-19T03:54:30Z

# Task Assignment: teamwork_preview_explorer_m6_gen4_3

## Identity
- Archetype: teamwork_preview_explorer
- Role: CLI msg Subcommand & Integration Test Strategy Explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_3/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md`

## Exploration Mission: CLI msg Subcommand & Integration Test Strategy
Investigate the CLI `msg` client subcommand and comprehensive test architecture:
1. Daemon & CLI Entrypoint in `Sources/omniblackd/main.swift`:
   - Inspect command line argument parsing in `Sources/omniblackd/main.swift`.
   - How `omniblackd msg <command> [args...]` should be intercepted and dispatched:
     - Examples: `omniblackd msg focus left`, `omniblackd msg swap right`, `omniblackd msg get_state`, `omniblackd msg reload_config`.
   - Implementation of the lightweight UNIX socket client in `omniblackd`:
     - Connect to `~/.config/omniblack/omniblack.sock` with a configurable connection timeout (e.g. 2.0s).
     - Format JSON-RPC command payload.
     - Send request over socket, wait for response.
     - Format and output response to `stdout` (or formatted JSON for `get_state`).
     - If socket doesn't exist or daemon is not running, output helpful error to `stderr` and exit with non-zero status code (e.g. 1).
2. Daemon Startup & Socket Initialization:
   - When `omniblackd` starts without `msg` (as the daemon), verify how the IPC server is instantiated and bound to `LiveWindowManager` / `OmniCore`.
3. Design Comprehensive Test Strategy:
   - Design test cases for:
     - Socket server start, stop, client connect, round-trip echo/ping.
     - Testing each of the 13 IPC commands via socket.
     - Testing `get_state` schema verification and accuracy against live window state.
     - Testing malformed JSON, unknown method, missing parameters, and error responses.
     - Testing concurrent client requests (e.g. 10 simultaneous clients).
     - Testing socket cleanup and recovery after simulated crash/restart.
4. Write your comprehensive analysis and recommendations to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_3/handoff.md`.
   Report back with your key findings via send_message.
