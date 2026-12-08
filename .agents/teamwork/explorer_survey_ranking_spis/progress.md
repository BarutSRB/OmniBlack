# Progress — Explorer Survey Ranking & SPIs

- **Status**: Reverse engineering analysis complete; authoring comprehensive handoff specification
- **Last visited**: 2026-09-24T22:34:30Z
- **Active Subtask**: Compiling exhaustive evidence-backed report in handoff.md

## Log
- 2026-09-24T22:26:45Z: Initialized task workspace, briefing, and dispatch review. Commencing probing of system frameworks.
- 2026-09-24T22:27:34Z: Queried Objective-C runtime across macOS 27.2 shared cache; discovered 179 ranking-specific classes (`PRSRankingItem`, `SSRankingManager`, `SSMixedRankingConfig`, `_CSRankingTreeModel`, etc.).
- 2026-09-24T22:28:42Z: Extracted exact default coefficients, weights, decay rates, and saturation limits from `SSMixedRankingConfig` (e.g. `kMDItemDisplayName` = 9.0, `freshnessDecayRate` = 2.674179e-07, `engagementDecayRate` = 4.407987e-08).
- 2026-09-24T22:29:20Z - 22:31:20Z: Executed LLDB interactive assembly disassembly on live system framework implementations. Reverse engineered exact mathematical formulas for:
  - Composite multi-attribute score combination (`combineScores:config:`)
  - Field availability normalization (`_availability:weightSumPresent:config:`)
  - Logarithmic length penalty factor (`_lengthPenaltyFactorForField:field:config:`)
  - Frecency exponential engagement decay (`_getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:`)
  - Sigmoidal / power-law freshness decay (`_scoreResultFreshness:config:`)
  - Span calculator metrics (`orderedSpan`, `unorderedSpan`, `pairDist`)
- 2026-09-24T22:32:00Z: Probed `Metadata.framework`, `mds`, and `corespotlightd` Mach IPC services, bootstrap names, and restricted entitlements (`com.apple.private.spotlight.search.internal`, `com.apple.metadata.mds`).
- 2026-09-24T22:33:40Z: Reverse engineered query tokenization, diacritic normalization flags (`0x89` prefix, `0x81` substring), `spellCorrectedAppMinQueryLen` = 4, and top-hit tie breaking logic.
- 2026-09-24T22:34:30Z: Commenced final synthesis into `handoff.md`.
