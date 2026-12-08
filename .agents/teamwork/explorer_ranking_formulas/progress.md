# Progress: Explorer Ranking Formulas
Last visited: 2026-09-25T05:23:30Z
- [x] Initialized BRIEFING.md and DISPATCH.md
- [x] Reviewed ORIGINAL_REQUEST.md and docs/spotlight_reverse_engineering.md
- [x] Inspected SpotlightServices.framework binary, classes, methods, and constants via CLI tools
- [x] Extracted complete SSMixedRankingConfig parameter table (all defaults, static values, runtime values, thresholds)
- [x] Disassembled and verified all scoring routines across SSMixedRankingScoring, SSMixedRankingConfig, PRSRankingItem, and PRSRankingUtilities
- [x] Extracted exact mathematical formulas matching arm64e disassembly (composite score, normalization, length penalty, availability, specificity, multi-term bonuses, engagement decay, lifetime saturation, Hill freshness, type bonuses, tie-breaking tree)
- [x] Validated CoreSpotlight query ranking configuration (CSUserQueryRankingConfiguration)
- [x] Completed comprehensive handoff report (handoff.md)
