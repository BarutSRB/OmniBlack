# Project: macOS Spotlight Reverse Engineering & 1:1 Swift Specification

## Architecture
- **Reverse Engineering Target**: macOS 27.2 (Darwin 27.2.0 arm64e) Spotlight subsystem.
- **Subsystems Analyzed**:
  1. **Applications Tab Pipeline**: `Spotlight.app`, `Spotlight.framework`, `SpotlightServices.framework`, `CoreServices/LaunchServices`, `CoreDuet`, `BiomeStreams`.
  2. **Files Tab Pipeline**: `mds`, `mds_stores`, `corespotlightd`, `CSFilesSearchQuery`, `CSFilesSearchQueryContext`, `SpotlightIndex`, Darwin `fsgetpath`.
  3. **Ranking & Frecency Pipeline**: `SSMixedRankingScoring`, `SSMixedRankingConfig`, `PRSRankingUtilities`, `SSFuzzyMatchScoring`, `_CSRankingTreeModel`.
  4. **Private SPIs & IPC**: Mach bootstrap services (`com.apple.metadata.mds`, `com.apple.spotlight.SearchAgent`), MIG routines (`idoStoreAttributesFromImporter`), and Objective-C runtime SPIs.
- **Target Deliverable**: Actionable technical specification committed to `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` for an exact 1:1 Swift implementation adhering to Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) and OmniBlack's Restricted/Private API hierarchy.

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | Applications Discovery & Search Roots | SPAppManager hardcoded search roots (_appSources) and LaunchServices LSApplicationRecord enumeration | M1 (Apps) | Explorer 1 |
| 2 | Bundle Metadata Extraction & Zero-Disk Locales | _LSLocalizedStringRecord (allStringValues), CFBundleAlternateNames, URL schemes (LSClaimRecord) | M1 (Apps) | Explorer 1 |
| 3 | Indexing Lifecycle & Vnode Invalidation | SPAppManager vnode watching (mask 0x27: NOTE_DELETE\|WRITE\|EXTEND\|RENAME) & LSApplicationWorkspaceObserver | M1 (Apps) | Explorer 1 |
| 4 | Launch Tracking & Biome SEGB Stream Reader | CoreDuet entitlement analysis and direct parsing of Biome App.InFocus 512KB SEGB protobuf ring buffers | M1 (Apps) | Explorer 1 |
| 5 | Files Tab Pipeline & CSFilesSearchQuery | Private SPI CSFilesSearchQuery and CSFilesSearchQueryContext (flags 0x200000 / 0x200080 fsOnly) | M2 (Files) | Explorer 2 |
| 6 | Sub-Microsecond Kernel OID Path Resolution | Resolving compact <OID>-<fsid> result tokens via Darwin kernel fsgetpath syscall | M2 (Files) | Explorer 2 |
| 7 | Category Classification Taxonomy | Mapping _kMDItemGroupId (1-16) to UTIs, MIME types, extensions, and MDPredicate.plist rules | M2 (Files) | Explorer 2 |
| 8 | Exclusion & Privacy Rules Architecture | VolumeConfiguration.plist, APFS DataVolume sync, .metadata_never_index, TCC and sandbox verification | M2 (Files) | Explorer 2 |
| 9 | Scoring & Length Penalty Formulas | SSMixedRankingScoring composite score formula and logarithmic field length penalty factor L_ref / P | M3 (Ranking) | Explorer 3 |
| 10 | Frecency Engagement Decay & Bayesian Shrinkage | PRSRankingUtilities 4-tier binning, lambda_eng exponential decay with confidence weight and baseline | M3 (Ranking) | Explorer 3 |
| 11 | Freshness & Word-Boundary Scoring | Sigmoidal Hill curve and exponential freshness decay models, SSFuzzyMatchScoring +10/+9 bonuses | M3 (Ranking) | Explorer 3 |
| 12 | Top-Hit Selection & Tie-Breaking | Decision tree: exact launch string > root volume app > composite score float comparison > localized sort | M3 (Ranking) | Explorer 3 |
| 13 | Private Frameworks, SPIs & Schema Definitions | Decompiled SPI signatures for SpotlightServices, CoreSpotlight, Metadata, and mds Mach IPC | M4 (SPIs) | Explorer 2, 3 |
| 14 | Swift 6 Strict Concurrency Architecture Specification | Production-ready, zero-stub Swift 6 blueprints committed to docs/spotlight_reverse_engineering.md | M5 (Doc Synthesis) | Worker 1 |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Survey & Reverse Engineering | Deep-dive reverse engineering of system binaries via 3 specialized Explorers | none | DONE |
| M1 | Master Document Synthesis | Author /Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md compiling all reverse engineered findings | M0 | IN_PROGRESS |
| M2 | Review & Challenge | Independent multi-perspective technical review and adversarial challenge verification | M1 | PENDING |
| M3 | Forensic Integrity Audit | Systematic authenticity, zero-stub, and compliance audit by Forensic Auditor | M2 | PENDING |
| M4 | Sentinel Final Handoff | Final delivery report to parent Sentinel agent | M3 | PENDING |

## Code Layout
- Documentation Deliverable: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`
- Orchestrator Metadata: `/Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_1/`
- Survey Artifacts:
  - `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_apps/handoff.md`
  - `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files/handoff.md`
  - `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/handoff.md`
