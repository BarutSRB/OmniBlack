# Progress — HardwareBorderManager Investigation

- Status: Completed investigation and handoff report
- Last visited: 2026-09-19T02:09:05Z
- Completed:
  - Explored `HardwareBorderManager.swift` and `HardwareBorderView.swift`
  - Explored `singleBorderOnly` enforcement and legacy dictionary removal
  - Traced allocation, reuse, and lifecycle of `HardwareBorderWindow`
  - Traced focus loss and `orderOut(nil)` semantics
  - Analyzed edge cases (`refreshFocusedWindowFrame`, `handleAppActivated`, `wm.onFocusChanged`, property setters)
  - Verified tests pass via `swift test` (290/290 passed)
  - Updated BRIEFING.md
  - Wrote 5-component `handoff.md`
- Next:
  - Send message to parent orchestrator
