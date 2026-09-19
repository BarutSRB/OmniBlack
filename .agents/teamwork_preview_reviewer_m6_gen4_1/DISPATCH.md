# Task Assignment: teamwork_preview_reviewer_m6_gen4_1

## Identity
- Archetype: teamwork_preview_reviewer
- Role: Reviewer (M6 IPCSocketServer & Protocol Review)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_1/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md`

## Review Mission: IPCSocketServer & JSON-RPC 2.0 Protocol
Objectively review and adversarially analyze the socket server implementation in `Sources/OmniCore/IPCSocketServer.swift`:
1. Inspect `Sources/OmniCore/IPCSocketServer.swift`:
   - Verify POSIX directory creation (`0700`) and socket file permissions (`chmod 0600`) after `bind()`.
   - Verify `SO_NOSIGPIPE` on serverFD, accepted client sockets, and client connections.
   - Verify non-blocking probe `connect()` to detect active daemons vs. safe stale socket cleanup on crash.
   - Verify concurrent client dispatch on background queues with 2.0s timeouts (`SO_RCVTIMEO`/`SO_SNDTIMEO`).
   - Verify standard JSON-RPC 2.0 protocol support: `jsonrpc: "2.0"`, `id`, `method`, `params`, `result`, `error`.
   - Verify standard error codes: -32700, -32600, -32601, -32602, -32603.
   - Verify dual-mode parsing preserving 100% backward compatibility for raw token commands (`focus left`).
2. Run verification commands:
   - `swift test --filter IPCSocket`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`
3. Write your handoff report to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_1/handoff.md`
   with an explicit verdict: **APPROVE** or **REQUEST_CHANGES**, and report back via send_message.
