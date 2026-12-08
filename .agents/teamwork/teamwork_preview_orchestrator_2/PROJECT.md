# Project: Spotlight Reverse Engineering — Scoring Constants, Formulas & Files Suggestions Row

## Architecture
- **Target OS**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`)
- **Target Binaries & Frameworks**:
  - `/System/Library/PrivateFrameworks/SpotlightServices.framework` (`SSMixedRankingScoring`, `SSMixedRankingConfig`, `PRSRankingItem`, `PRSRankingUtilities`)
  - `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/corespotlightd` & `/System/Library/Frameworks/CoreSpotlight.framework` (`CSFilesSearchQuery`, flag `0x200080`)
  - `/System/Library/PrivateFrameworks/SpotlightUIServices.framework` (`SPUISSectionBuilderHandler`, `SPUISFilesBrowseSectionBuilder`, `SPUISFileResultBuilder`)
  - `/System/Library/PrivateFrameworks/SearchUI.framework` (`SearchUIHorizontallyScrollingSectionModel`, `SearchUIHorizontallyScrollingCardSectionRowModel`)
  - `/System/Library/PrivateFrameworks/SpotlightFoundation.framework` (`SPSpotlightRecentsCache`, `SPCacheManager`)
  - Biome Streams (`~/Library/Biome/streams/restricted/App.DocumentInteraction/local`, `~/Library/Biome/streams/restricted/App.InFocus/local`)
- **Master Deliverable**:
  - `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` (3,515 lines, fully verified)

## Feature Inventory
| # | Feature | Description | Milestone | Status |
|---|---------|-------------|-----------|--------|
| 1 | Complete Empirical Scoring Constants Table | 95-property catalog from `SSMixedRankingConfig` (all static defaults, runtime values, weights, decay rates, bonuses, thresholds, display limits) | M1 | DONE |
| 2 | Exact Mathematical Ranking Formulas & Disassembly | Verbatim mathematical formulas: composite score normalization ($w_{\text{sum}}$ division), logarithmic length penalty, availability, query specificity, multi-term concentration tiers, term evaluation, Bayesian frecency decay, Hill freshness, type bonuses, and tie-breaking decision tree with machine epsilon $\epsilon=2^{-23}$ | M1 | DONE |
| 3 | Files Suggestions Subsystem Architecture | Data feeds: Biome restricted ring buffer `App.DocumentInteraction` (`BMAppDocumentInteraction`), `corespotlightd` recents (`kMDItemLastUsedDate > 0`), and `CoreDuet` migration | M2 | DONE |
| 4 | Query Triggers & State Differentiation | Zero-query state (`SPSearchQueryContext.queryKind == 12` for Files Browse vs `14` for Apps Browse vs `0` for Active Query), section ID `com.apple.spotlight.zkw.files`, and bundle `com.apple.spotlight.dec.zkw.recents` | M2 | DONE |
| 5 | Candidate Nomination, Ranking & Pruning | 100-item candidate pool, Hill power law freshness ($P_0=120\text{d}, \gamma=1.5, S=0.3$) scaled by interaction type (write: 1.0, read: 0.75), app affinity ($1.35\times$ boost), deduplication by APFS inode OID / `fsgetpath`, and pruning to top 7 items | M2 | DONE |
| 6 | Private SPIs & Presentation Contracts | `SPUISFilesBrowseSectionBuilder` (`useWiderBrowseView` queries `SUIWiderFilesBrowseViewEnabled`, 5 or 7 columns, `displayStyle == 3` carousel), `SearchUIHorizontallyScrollingSectionModel`, `SPUISFileResultBuilder` with QuickLook thumbnail badged with `SFAppIconImage`, `SPSpotlightRecentsCache` SPI | M2 | DONE |
| 7 | Swift 6 Production Blueprint (`OmniSpotlightFileSuggestionsEngine`) | Actor-isolated, `-strict-concurrency=complete`, zero stub policy, Biome SEGB ring buffer parser + `CSFilesSearchQuery` recents + Bayesian frecency decay + Hill freshness + live carousel model generation | M3 | DONE |
| 8 | Empirical Live System Verification Probe | Standalone Swift probe script (`probe_spotlight_ranking_suggestions.swift`) validating SPIs, scoring constants, and live file suggestions against macOS 27.2 (100% pass) | M3 | DONE |
| 9 | Master Specification Integration | Full synthesis into `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` expanding Sections 1, 3 (new 3.9), 4 (new 4.9-4.11), 5 (new 5.4), 6 (new 6.5), and 7 (new 7.1.6) | M3 | DONE |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| 0 | Scope Survey & Technical Investigation | Parallel exploration across SpotlightServices, CoreSpotlight, SpotlightUIServices, and Biome | none | DONE |
| 1 | Ranking Formulas & Constants Deep Dive | Binary reverse engineering of SSMixedRankingScoring & SSMixedRankingConfig | M0 | DONE |
| 2 | Files Suggestions Row Architecture | Reverse engineering candidates, data streams, triggers, and SPIs | M0 | DONE |
| 3 | Master Specification Synthesis & Swift 6 Blueprint | Integration into docs/spotlight_reverse_engineering.md + probe script | M1, M2 | DONE |
| 4 | Multi-Agent Review & Forensic Audit Gate | Reviewers, Challengers, and Forensic Auditor verification (Iteration 2) | M3 | DONE (Gate: PASS) |

## Code Layout & Deliverables
- Master Specification: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`
- Orchestrator Working Directory: `/Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_2`
