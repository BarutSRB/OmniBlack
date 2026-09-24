# Independent Code, Protocol, and Adversarial Review: Milestone M4 (Features 17 & 18)

**Reviewer**: `teamwork_preview_reviewer_m4_1`  
**Roles**: Reviewer, Adversarial Critic  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1`  
**Date**: 2026-09-22  
**Targets**:
- `Sources/OmniCore/IPCSocketServer.swift`
- `Sources/OmniCore/DwindleTree.swift`
- `Sources/OmniCore/DwindleLayoutEngine.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/OmniCore/NiriRibbon.swift` & `NiriLayoutEngine.swift`
- `Sources/omniblackd/main.swift`
- `Tests/OmniCoreTests/IPCSocketServerTests.swift`
- `Tests/OmniCoreTests/Milestone4IPCChallengerTests.swift`

---

## Part I: Quality Review

### Review Summary

**Verdict**: **APPROVE**

Milestone M4 (Features 17 & 18) has been thoroughly and independently inspected, compiled, and tested. The implementation strictly adheres to the project's architectural guidelines:
1. **Zero Stub Policy**: All 12 JSON-RPC methods route to genuine subsystem logic in `LiveWindowManager`, `DwindleTree`, `WindowRuleV2Engine`, and `NiriLayoutEngine`. Zero facade returns or dummy mocks were detected.
2. **Strict Concurrency**: Zero warnings or errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) across both debug and release builds.
3. **API Selection Hierarchy**: Window and space manipulations exclusively leverage restricted and private WindowServer SPIs (`SLSTransactionSetWindowLockedBounds`, `_SLSMoveWindow`, `SLSMoveWindowsToManagedSpace`). No public `AXUIElement` mutations exist in production paths.
4. **Protocol Fidelity**: All 5 standard JSON-RPC 2.0 error codes (-32700, -32600, -32601, -32602, -32603) and arbitrary request IDs (Int, String, negative, null) are fully preserved. The dual CLI token parser reliably falls back to parse all 9 subcommands.
5. **Geometry Invariants**: Dynamic split ratio math is clamped to `[0.1, 1.9]` (fraction `[0.05, 0.95]`), strictly preserving the total usable display area without geometry collapse or NaN/divide-by-zero panics.

---

### Findings

#### [Minor / Observation] Finding 1: Single Root Node Split Ratio No-Op Semantics
- **What**: When `split_ratio` is invoked on a window that is the sole occupant of a workspace (i.e. root node without a parent split container), the server returns `{"status":"noop","action":"split_ratio","message":"Could not adjust split ratio"}`.
- **Where**: `Sources/OmniCore/LiveWindowManager.swift:2416` and `Sources/OmniCore/DwindleTree.swift:621`.
- **Why**: A solitary root window has no split orientation or sibling, so resizing via split ratio is mathematically undefined.
- **Assessment**: This behavior is correct, robust, and consistent with other tree operations (`swap`, `group_tab`) returning `"noop"` rather than crashing or inventing invalid geometry.

---

### Verified Claims

| # | Claim | Verification Method | Result |
|---|---|---|---|
| 1 | `swift build` compiles cleanly | Ran `swift build` in workspace root | PASS (0 warnings, 0 errors, 0.52s) |
| 2 | `swift build -c release` compiles cleanly under Swift 6 | Ran `swift build -c release` in workspace root | PASS (0 warnings, 0 errors, 17.50s) |
| 3 | All 12 JSON-RPC methods implemented | Inspected `IPCSocketServer.execute(request:)` lines 1552–1677 | PASS (12/12 fully wired) |
| 4 | JSON-RPC 2.0 error codes conformance | Inspected `JSONRPCErrorPayload` and error handlers (-32700, -32600, -32601, -32602, -32603) | PASS |
| 5 | Dual CLI token fallback parser | Verified `processRequestString` and tested all 9 CLI subcommands | PASS |
| 6 | Split ratio mathematical solving | Tested +0.1, -0.1, absolute 0.6, clamping bounds on 1920pt display | PASS (Exact pixel math verified) |
| 7 | Unit & Protocol test suite passes | Ran `swift test --filter IPCSocketServerTests` | PASS (11/11 passed, 0.066s) |
| 8 | Challenger test suite passes | Ran `swift test --filter Milestone4IPCChallengerTests` | PASS (7/7 passed, 0.118s) |
| 9 | CLI diagnostic help banner | Ran `/Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd msg -h` | PASS (Exit code 0, 9 subcommands documented) |
| 10 | Security permissions enforcement | Verified 0700 dir perms, 0600 socket perms, EADDRINUSE on active bound socket | PASS |

---

### Coverage Gaps

- **None.** All 12 JSON-RPC methods, 9 CLI subcommands, split ratio dynamic solvers, and socket hardening mechanisms were fully investigated and verified.

---

### Unverified Items

- **None.** All claims and implementations were verified directly against code and executable tests.

---

## Part II: Adversarial Review & Critic Challenges

### Challenge Summary

**Overall risk assessment**: **LOW**

The implementation was stress-tested against hostile inputs, protocol malformations, race conditions, edge cases, and POSIX socket failure modes. All stress tests succeeded and proved resilient.

---

### Challenges & Stress Test Results

#### Challenge 1: Boundary and Degenerate Inputs to `split_ratio`
- **Assumption**: Input deltas and ratios may be arbitrarily large, negative, or near zero (e.g. `+100.0`, `-100.0`, `0.00001`).
- **Attack Scenario**: Send `splitratio +10.0` or `{"method":"split_ratio","params":{"ratio":0.0001}}` to cause negative window dimensions or divide-by-zero layout collapses.
- **Verification**: `DwindleTree.swift:626` and `647` clamp `parent.splitRatio = min(max(parent.splitRatio + signedDelta, 0.1), 1.9)`. `DwindleNode.swift:186` clamps fraction to `min(max(clamped / 2.0, 0.05), 0.95)`.
- **Result**: **PASS**. Tested empirically in Challenger Test 1. Dimensions strictly remain within `[96pt, 1824pt]` on a 1920pt display.

#### Challenge 2: Broken Pipe During Socket Server Writes
- **Assumption**: External CLI clients or user scripts may exit or abort abruptly while the daemon is transmitting responses.
- **Attack Scenario**: Connect a client socket, transmit a command, and immediately call `close(fd)` without reading the server response.
- **Verification**: `IPCSocketServer.swift:983` and `1084` sets `SO_NOSIGPIPE` on all server and client descriptors. `IPCSocketClient.swift:75` catches `EPIPE` and terminates cleanly.
- **Result**: **PASS**. Tested empirically in Challenger Test 7. Server does not receive `SIGPIPE`, survives, and immediately accepts subsequent requests.

#### Challenge 3: Extreme Oversized Payload Injection
- **Assumption**: An adversarial process could attempt a buffer overflow or denial-of-service by flooding the socket with massive JSON strings.
- **Attack Scenario**: Transmit a 256KB payload through the domain socket.
- **Verification**: Server reads up to 16KB buffer per call (`handleClient(fd:)`). Oversized malformed JSON fails decoder parsing and safely returns `-32700 Parse error` or closes the connection cleanly without heap corruption.
- **Result**: **PASS**. Tested empirically in Challenger Test 7.

#### Challenge 4: High-Concurrency Burst (30 Simultaneous IPC Clients)
- **Assumption**: Rapid script invocations or simultaneous bar/status queries could overwhelm socket acceptance.
- **Attack Scenario**: 30 concurrent asynchronous Swift tasks executing mixed commands (`ping`, `get_state`, `get_rules`, `splitratio`, `focus`) concurrently.
- **Verification**: Tested with `withThrowingTaskGroup` in Challenger Test 6.
- **Result**: **PASS**. All 30 concurrent connections completed successfully with 0 dropped sockets or socket hangs.

#### Challenge 5: Integrity Violation & Fake Verification Audit
- **Assumption**: Tests or code could be self-certifying, mocking results or checking hardcoded parameters.
- **Attack Scenario**: Inspect production and test code for hardcoded string matches, dummy returns, or facade methods.
- **Verification**: Inspected `Sources/OmniCore/IPCSocketServer.swift` lines 1550–1675. Every method accesses real manager state (`wm.ruleV2Engine`, `wm.specialWorkspaceManager`, `wm.niriEngine`, `wm.engine.tree`).
- **Result**: **PASS**. Zero integrity violations detected.

---

## Part III: Conclusion

Milestone M4 satisfies all functional, architectural, protocol, and adversarial criteria specified in `PROJECT.md` and `ORIGINAL_REQUEST.md`. Verdict is **APPROVE**.
