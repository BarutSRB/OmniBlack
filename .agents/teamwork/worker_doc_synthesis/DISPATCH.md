# Dispatch: Master Document Synthesis Worker

## Working Directory
/Users/barut/OmniBlack/.agents/teamwork/worker_doc_synthesis

## Input Artifacts
Read the authoritative user request and all 3 reverse engineering reports:
- Authoritative User Request: `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md`
- Applications Tab Report: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_apps/handoff.md`
- Files Tab Report: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_files/handoff.md`
- Ranking & SPIs Report: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_ranking_spis/handoff.md`
- Project Blueprint: `/Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_1/PROJECT.md`

## Mission
Author the exhaustive, definitive master technical specification report committed directly to:
`/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`

### Core Requirements
1. **Executive Summary & Architecture Overview**: Complete data flow diagrams (ASCII/Mermaid) and subsystem boundaries.
2. **Reverse Engineered Applications Tab**:
   - Discovery paths, LaunchServices cataloging (`LSApplicationRecord`, `_LSCopyAllApplicationURLs`).
   - Bundle metadata extraction: `Info.plist`, zero-disk localized names (`_LSLocalizedStringRecord.allStringValues`), `CFBundleAlternateNames`, URL schemes (`LSClaimRecord`).
   - Indexing lifecycle: Kernel vnode watch (mask `0x27: NOTE_DELETE|NOTE_WRITE|NOTE_EXTEND|NOTE_RENAME`), `LSApplicationWorkspaceObserver`.
   - Launch tracking & frecency: CoreDuet `_DKKnowledgeStore` restricted entitlement analysis vs Biome `App.InFocus` 512KB SEGB protobuf ring buffers.
3. **Reverse Engineered Files Tab**:
   - Daemons & IPC: `mds`, `mds_stores`, `corespotlightd`, Mach services (`com.apple.metadata.mds`, `com.apple.spotlight.SearchAgent`).
   - Query engine: Private SPI `CSFilesSearchQuery` and `CSFilesSearchQueryContext` (flag bitmask: `0x200000` / `0x200080` `fsOnly`).
   - Sub-microsecond Darwin kernel `fsgetpath` inode OID path materialization.
   - Fast filename indexing vs deep content indexing (`.Spotlight-V100` store, `0.indexPostings`, `psid.db`).
   - Full Category Taxonomy table: `_kMDItemGroupId` (1-16), UTIs, MIME types, extensions, `MDPredicate.plist` rules.
   - Exclusion & Privacy: `VolumeConfiguration.plist`, APFS DataVolume synchronization, `.metadata_never_index`, TCC/SIP sandbox gating.
4. **Logic, Ranking, and Frecency Algorithms**:
   - Exact mathematical formulas extracted from assembly:
     - Composite Score: `Score = w_text * S_text + w_eng * S_eng + w_fresh * S_fresh + w_ctx * S_ctx + w_type * S_type`
     - Logarithmic Field Length Penalty: `1.0 / (1.0 + P * ln(L / L_ref))` with exact reference lengths and penalty strengths.
     - Availability Normalization: `0.70 + 0.30 * R^0.80`
     - Frecency Decay & Bayesian Shrinkage: `lambda_eng = 4.407987e-8` (tau_1/2 ~ 182 days), `W = N_matched / (N_total + 5.0)`, baseline 0.709805, 4-tier binning (`PRSRankingUtilities`).
     - Freshness Hill power law and exponential decay models.
     - Bonus weights: exact match (+0.30), word boundary (+10 / +0.18), camelCase (+9), initials (+6.0).
     - Decision tree & tie-breaking: exact launch string > root volume app > composite score float comparison > localized sort.
5. **Private Frameworks, SPIs & Schema Definitions**:
   - Decompiled SPI method signatures, class hierarchies, Mach MIG routines (`idoStoreAttributesFromImporter`), property types.
6. **Swift 6 Strict Concurrency Implementation Blueprint**:
   - Production-ready, zero-stub Swift 6 code modules (`.swiftLanguageMode(.v6)` compliant).
   - Complete actor-isolated engines: `OmniSpotlightApplicationEngine`, `OmniSpotlightFileEngine`, `OmniSpotlightRankingEngine`.
   - Adhere strictly to OmniBlack's API Selection Hierarchy: Restricted API (1st) > Private API (2nd) > Public API (Avoid).

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Deliverable
Write the master file to `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` and write your handoff report to:
`/Users/barut/OmniBlack/.agents/teamwork/worker_doc_synthesis/handoff.md`
