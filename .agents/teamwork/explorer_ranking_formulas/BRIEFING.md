# BRIEFING — 2026-09-25T05:22:00Z

## Mission
Reverse engineer Spotlight ranking formulas, empirical scoring constants, and disassembled arm64e machine instructions across SpotlightServices.framework and CoreSpotlight.framework.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse engineer, assembly analyst, scoring formulas researcher
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_ranking_formulas
- Original parent: 2d985eab-910a-4601-861a-1faabd0fd02c
- Milestone: Requirement R1 - Exact Ranking Formulas & Empirical Scoring Constants

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Strictly read-only exploration. Do NOT edit any source code or docs.
- Write handoff report to /Users/barut/OmniBlack/.agents/teamwork/explorer_ranking_formulas/handoff.md
- Keep progress.md updated

## Current Parent
- Conversation ID: 2d985eab-910a-4601-861a-1faabd0fd02c
- Updated: 2026-09-25T05:22:00Z

## Investigation State
- **Explored paths**:
  - SpotlightServices.framework (`SSMixedRankingConfig`, `SSMixedRankingScoring`, `PRSRankingItem`, `PRSRankingUtilities`)
  - CoreSpotlight.framework (`CSUserQueryRankingConfiguration`, `CSSuggestionsRanker`, `CSFilesSearchQueryContext`)
- **Key findings**:
  1. Complete parameter table extracted from `SSMixedRankingConfig` (all 65+ parameters, defaultStaticValues, defaultRuntimeValues).
  2. Disassembled `+[SSMixedRankingScoring combineScores:config:]` and `-[SSMixedRankingConfig mrScoreWeightSum]`: proved that composite score is explicitly normalized by weight sum `fdiv s0, s0, s8`.
  3. Reverse-engineered query specificity formula `Specificity(L) = max(0.50, min(1.0, 0.25 * (L - 2)))`.
  4. Disassembled all multi-term bonus routines: exact match (0.30 * W_f/W_max), prefix match (0.18 * W_f/W_max), phrase bonus (0.12), concentration bonus (tiered at 1.0 -> 0.12, >=0.667 -> 0.06, <0.667 -> 0.03), coverage bonus (0.30 * coverage_ratio * W_f/W_max).
  5. Disassembled single text field scoring: `RawScore = min(1.0, K + B_first_last * 0.20 + B_ngram * 0.15) * LengthPenaltyFactor`.
  6. Disassembled engagement decay: proved Bayesian shrinkage `W = N_matched / (N_total + 5.0)`, exponential half-life 181.99 days, blend with baseline anchor 0.709805, lifetime saturation `log(C+1)/log(50)`, and out-of-spotlight weight 0.10.
  7. Disassembled freshness scoring: Mode 0 Hill power law (pivot=120 days, power=1.5, strength=0.3, elapsed days capped at 1825.0 days / 5 years, Safari bookmarks fixed at 0.65). Mode 3 exponential (half-life 30.0 days).
  8. Disassembled type scoring: folder bonus (+3.0 to +4.0), apps (+2.5 to +3.0), Safari (+2.0), context match (+0.75 / -0.75), photo demotion (-0.25).
  9. Disassembled tie-breaking decision tree in `PRSRankingItem`: float comparison delta threshold is exactly `FLT_EPSILON = 2^-23` (`0x3e80000000000000`), followed by last used date, display name length, and localized alphabetical comparison.
- **Unexplored areas**: None for Requirement R1. All items analyzed and validated with disassembly.

## Key Decisions Made
- All formulas reconstructed verbatim from live arm64e disassembly instructions.

## Artifact Index
- handoff.md — Final 5-component handoff report
- progress.md — Liveness heartbeat and step tracker
- DISPATCH.md — Turn communication log
