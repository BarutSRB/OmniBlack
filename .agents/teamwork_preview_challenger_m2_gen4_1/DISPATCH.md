# DISPATCH — Challenger 1 for Milestone M2

## Identity
- Role: Adversarial Challenger (Milestone M2 Single Border Invariants & Churn)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m2_gen4_1
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Task
You are an Adversarial Challenger. Empirically verify Milestone M2:
Read:
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m2_gen4/handoff.md

Stress-test:
1. Rapid focus churn (switch focus across 50+ windows) — assert object identity `activeBorderWindow === prevWindow` (zero window allocation leaks).
2. Focus loss — call `focusWindow(id: 0)` and `unfocusActiveWindow()`, assert `isVisible == false` and movement group detached.
3. Tabbed container integration — verify switching between tabs in a container updates the single border to the active tab, and inactive tabs have zero borders.
4. Run `swift test` across all 296 tests.
5. Explicit verdict: `APPROVE` or `REQUEST_CHANGES`.

Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m2_gen4_1/handoff.md`.
Report back via send_message.

## 2026-09-19T02:16:30Z
You are teamwork_preview_challenger_m2_gen4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m2_gen4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m2_gen4_1/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m2_gen4/handoff.md.
Adversarially verify single-border singleton invariants, rapid focus churn, orderOut on focus loss, and zero background surfaces. Run swift test.
Write handoff.md with explicit verdict APPROVE or REQUEST_CHANGES and report back via send_message.

