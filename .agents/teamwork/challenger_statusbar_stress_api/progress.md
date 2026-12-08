# Progress — challenger_statusbar_stress_api

Last visited: 2026-09-26T00:43:00Z

## Status
- [x] Initialized DISPATCH.md and BRIEFING.md
- [x] Inspect `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`
- [x] Develop `/tmp/stress_actors.swift` (and mirrored to `/tmp/stress_status_bar_actors.swift`)
- [x] Compile with `swiftc -swift-version 6 -strict-concurrency=complete` and execute
- [x] Analyze empirical results:
  - 100 concurrent async tasks: PASSED (actor isolation intact, zero data races under Swift 6)
  - Registry duplicate ID / window ID mapping integrity: FAILED (ghost lookups, premature mapping destruction, leaked window IDs)
  - Boundary widths: FAILED (negative width CGRect standardizes to positive width bypassing 28.0 fallback; infinite width propagates -inf)
  - Priority & sorting predicate: FAILED (CRITICAL: violates strict weak ordering with transitivity cycle A < B < C < A; priority inversion where third-party displaces system items)
  - Notch clearance: FAILED (CRITICAL: unclipped neverClip item intersects notch [1140, 1420] at x=1306; blind notch marching allocates slots directly across physical cutout)
  - Screen width overflowing: FAILED (items overflow to negative X with isClipped=false; leadingMargin is dead code)
- [x] Overall verdict: REJECT
- [ ] Document findings in `handoff.md`
- [ ] Update `BRIEFING.md`
- [ ] Send message to parent
