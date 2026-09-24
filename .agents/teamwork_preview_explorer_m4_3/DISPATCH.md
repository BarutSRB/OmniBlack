## 2026-09-22T05:08:04Z
Task:
Design test architecture and empirical verification harnesses for Milestone M4 (Features 17, 18):
1. Inspect existing tests in Tests/OmniCoreTests/ (check `IPCSocketServerTests.swift` if it exists, or similar tests).
2. Design comprehensive unit and integration tests for:
   - Socket server lifecycle, JSON-RPC serialization, unknown methods, malformed JSON, and parameter validation.
   - Dynamic split ratio adjustment (`splitratio +0.1`, `splitratio -0.1`, `splitratio 0.6`) verifying that window frames actually update proportionally in the dwindle layout.
   - Special workspace toggles and window migrations via IPC.
   - Window rules v2 dynamic injection and evaluation via IPC.
   - Niri column focus, width presets, consumption, and expulsion via IPC.
   - Layout mode switching between dwindle and ribbon via IPC.
3. Formulate edge cases: rapid concurrent socket requests, disconnects during write, oversized payloads, invalid JSON-RPC IDs.
4. Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_3/analysis.md and handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_3/handoff.md.
5. Send a brief message to parent pointing to your handoff report.
