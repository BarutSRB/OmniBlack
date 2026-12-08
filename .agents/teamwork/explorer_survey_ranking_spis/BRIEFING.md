# BRIEFING — 2026-09-24T22:35:15Z

## Mission
Reverse engineer macOS Spotlight's Scoring, Ranking, Frecency Algorithms & Private Frameworks/SPIs (SpotlightServices, CoreSpotlight, Metadata, mds Mach IPC).

## 🔒 My Identity
- Archetype: Spec Miner / Reverse Engineering Specialist
- Roles: Ranking, Scoring, Frecency & Private SPI Reverse Engineering Specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis
- Original parent: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Milestone: Spotlight Reverse Engineering & Ranking Specification

## 🔒 Key Constraints
- Strictly read-only on project codebase (no production code modifications).
- Strict adherence to OmniBlack API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid).
- Evidence-backed: exact mathematical formulas, decompiled SPI headers, class structures, weights, decision trees, frecency decay parameters.
- Inspect system frameworks directly (/System/Library/PrivateFrameworks/SpotlightServices.framework, CoreSpotlight, Metadata, mds Mach IPC).

## Current Parent
- Conversation ID: b2e1efc2-24b2-4031-8855-7e6411467bbd
- Updated: 2026-09-24T22:35:15Z

## Task Summary
- **What to build**: Comprehensive reverse engineering specification report on Spotlight ranking, frecency, and SPIs.
- **Success criteria**: Exact mathematical formulas, tokenization/matching rules, frecency decay models, decompiled SPI headers, and class definitions for 1:1 Swift implementation.
- **Interface contracts**: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md
- **Code layout**: Report delivered to `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/handoff.md`

## Key Decisions Made
- Decompiled and mathematically mapped length penalties: $1.0 / (1.0 + P \cdot \ln(L / L_{\text{ref}}))$.
- Reverse engineered composite scoring: linear sum of 5 orthogonal sub-scores with default 1.0 weights.
- Reverse engineered frecency decay: exponential decay ($\lambda = 4.407987\times 10^{-8}\text{ s}^{-1}, \tau_{1/2} = 182\text{ days}$) blended with Bayesian confidence anchor against baseline $0.709805$.
- Reverse engineered freshness: 120-day sigmoidal Hill curve ($\gamma = 1.5, S = 0.30$) and 30-day exponential decay mode.
- Decompiled SPI headers for `SpotlightServices`, `CoreSpotlight`, `Metadata`, and identified Mach IPC ports (`com.apple.metadata.mds`, `com.apple.metadata.mds.index`).

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/handoff.md` — Final deliverable report (549 lines, comprehensive)
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/progress.md` — Liveness and execution progress tracker
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/DISPATCH.md` — Original dispatch assignment
