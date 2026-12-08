# Dispatch: Explorer Survey Ranking & SPIs

## Working Directory
/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis

## Mission
Reverse engineer macOS Spotlight's Scoring, Ranking, Frecency Algorithms & Private Frameworks/SPIs:
1. Exact scoring mathematical formulas and decision trees:
   - Query tokenization rules, word boundary handling.
   - Prefix matching, exact matching, substring matching, acronym / initials matching, typo tolerance / edit distance algorithms.
   - Weights and coefficients assigned to title / displayName vs filename vs content vs keywords vs bundle identifier.
2. Frecency formula:
   - Mathematical model combining frequency (launch/open/access count) and recency decay (exponential decay, half-life formula, time buckets).
   - Logarithmic scaling, saturation caps, and normalization.
3. Category weights, top hits selection thresholds, and tie-breaking algorithms.
4. Private frameworks and SPI definitions:
   - `SpotlightServices.framework` (e.g. `SSRankingManager`, `PRSRankingItem`, `PRSRankingConfiguration`, `SSBaseFormatManager`, `PRSModelResourceLoader`).
   - `CoreSpotlight.framework` (`CSSearchQuery`, `CSIndexConnection`, private options).
   - `Metadata.framework` (private `MDQueryCreate`, `_MDQuerySet...`, `MDItemCopyAttributes`).
   - `mds` daemon Mach IPC protocols.
5. Decompiled SPI method signatures, class hierarchies, property types, and private notification names.
6. Adherence to OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid).
7. Tool usage: Inspect `/System/Library/PrivateFrameworks/SpotlightServices.framework`, `/System/Library/Frameworks/CoreSpotlight.framework`, `/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework`, using otool, nm, strings, class-dump / runtime inspection, Ghidra if available.

## Authoritative User Request
/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

## Deliverable
Write your comprehensive evidence-backed report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/handoff.md`
