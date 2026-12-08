# Orchestrator Handoff Report: Spotlight Reverse Engineering & Files Suggestions Master Deliverable

**Author**: Project Orchestrator (`teamwork_preview_orchestrator_2`)  
**Parent Sentinel**: `a82a8ee3-1c24-4d32-96a6-8d6b21b73f12`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_2`  
**Workspace Root**: `/Users/barut/OmniBlack`  
**Master Specification Deliverable**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Total Iterations**: 2  
**Final Gate Verdict**: **PASS** (Reviewers: APPROVE, Challengers: APPROVE, Forensic Auditor: CLEAN)  
**Status**: 100% COMPLETE & VERIFIED  
**Date**: 2026-09-25T06:05:00Z  

---

## 1. Observation

A full reverse engineering investigation and empirical verification of macOS Spotlight's ranking formulas, empirical scoring constants, and the "Files Suggestions row" subsystem was conducted on macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`). The findings have been fully synthesized into the master technical specification at `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` (3,515 lines).

### 1.1 Requirement R1: Exact Ranking Formulas & Empirical Scoring Constants
- **95 `SSMixedRankingConfig` Properties Table**: Fully cataloged all 95 properties, Objective-C type encodings, empirical values, categories, and architectural roles via live runtime reflection (`class_copyPropertyList` and `class_copyIvarList`).
  - Feature weights: $w_{\text{text}}=1.0, w_{\text{eng}}=1.0, w_{\text{fresh}}=1.0, w_{\text{ctx}}=1.0, w_{\text{type}}=1.0$.
  - Text scoring field weights ($W_f$): `kMDItemDisplayName` (9.0), `firstMatchedAltName` (9.0), `identifier` (7.0), `kMDItemPath` (7.0), `displayNameInitials` (6.0), `kMDItemAuthors` (6.0), `kMDItemTitle` (5.5), `kMDItemDescription` (4.0), `kMDItemFSName` (2.0), `_kMDItemSnippet` (2.0), `kMDItemContentURL` (2.0), `kMDItemKind` (2.0).
  - Logarithmic length penalties: reference lengths ($L_{\text{ref}}$) and penalty strengths ($P$) per field (e.g. Snippet: $L_{\text{ref}}=80, P=0.80$; FSName: $L_{\text{ref}}=100, P=0.40$).
  - Alignment bonuses: Exact Match (+0.30), Coverage (+0.30), Prefix Start (+0.18), Phrase (+0.12), Concentration (+0.12 / +0.06 / +0.03), First/Last Term (+0.20), N-Gram (+0.15).
  - Bayesian frecency decay: $\lambda_{\text{eng}} = 4.407987 \times 10^{-8} \text{ s}^{-1}$ ($\tau_{1/2} = 181.99\text{ days}$), confidence denominator $K = 5.0$, baseline anchor $B = 0.709805$, out-of-spotlight weight $0.10$, lifetime count saturation count $50$ via $\frac{\ln(C+1)}{\ln(50)}$.
  - Hill power law freshness: inflection pivot point $P_0 = 120.0\text{ days}$, exponent $\gamma = 1.50$, amplitude $S = 0.30$, 5.0-year cap ($1,825.0$ days), score range $[0.354974, 0.650000]$.
  - Rapid exponential freshness: $\lambda_{\text{fresh}} = 2.674179 \times 10^{-7} \text{ s}^{-1}$ ($\tau_{1/2} = 30.0\text{ days}$), formula $0.50 \cdot \exp(-\lambda_{\text{fresh}} \Delta t) + 0.50$, range $[0.50, 1.00]$.
  - Apple Intelligence / ML ranking flags: `askLLMEnabled: 1`, `serverTopHitsEnabled: 1`, `serverBlendingEnabled: 1`, `onenessDedupe: 1`.
- **Verbatim arm64e Disassembly Analysis**: Verified matching machine instructions across `/System/Library/PrivateFrameworks/SpotlightServices.framework`:
  - `+[SSMixedRankingScoring combineScores:config:]` at `0x1cf1bdeac`: weight accumulation, fused multiply-add, and explicit hardware normalization `fdiv s0, s0, s8` by active weight sum $\Sigma_W$ (`mrScoreWeightSum` at `0x1cf1bc02c`).
  - `+[SSMixedRankingScoring _lengthPenaltyFactorForField:field:config:]` at `0x1cf1c2728`.
  - `+[SSMixedRankingScoring _specificity:config:]` at `0x1cf1c3bbc`.
  - `+[SSMixedRankingScoring _availability:weightSumPresent:config:]` at `0x1cf1c3c68`.
  - `+[SSMixedRankingScoring _concentrationBonus:...]` at `0x1cf1c2f4c`.
  - `+[SSMixedRankingScoring _scoreResultFreshness:config:]` at `0x1cf1bfea4`.
  - `-[PRSRankingItem(Scoring) compareAppsTopHitCandidate:]` at `0x1cf1fc19c`: float difference comparison with machine instruction `0xd2e7d008` = `movz x8, #0x3e80, lsl #48` = `0x3e80000000000000` (exact IEEE-754 single-precision machine epsilon $\epsilon = 2^{-23} \approx 1.192093 \times 10^{-7}$).

### 1.2 Requirement R2: Reverse Engineering "The Files Suggestions Row"
- **Query Triggers & States**:
  - Zero-Query State (Spotlight opened without keystrokes): `SPSearchQueryContext.queryKind == 12` (`0x0C`, Files Browse / Suggestions Mode) vs `14` (`0x0E`, Apps Browse Mode) vs `0` (Active Query).
  - Section Bundle: `com.apple.spotlight.zkw.files` (Zero-Keyword Files) and `com.apple.spotlight.dec.zkw.recents` (Duet Expert Center).
  - Dispatcher: `SPUISSectionBuilderHandler` resolves `SPUISFilesBrowseSectionBuilder` because its `+supportsSection:queryContext:` explicitly matches `queryKind == 12`.
- **Data Feeds & CoreDuet Migration**:
  - Biome SEGB circular ring buffer: `~/Library/Biome/streams/restricted/App.DocumentInteraction/local/*` (1MB ring buffer, magic `SEGB`, Protobuf Tag `0x0a` for `itemURL` and Tag `0x12` for `fileIdentity` submessage).
  - CoreDuet migration: `knowledgeC.db` has migrated all document interactions off SQLite into high-throughput Biome SEGB streams.
  - `corespotlightd` recents: Fast-path local query via `CSFilesSearchQuery` (bitmask `0x200080`: `fsOnly | setIncludeMDResults`) querying `kMDItemLastUsedDate > 0`.
- **Candidate Nomination, Ranking & Pruning**:
  - 100-item candidate pool fetched from `SPSpotlightRecentsCache` and Biome.
  - Scored using modified Hill power law freshness ($P_0=120\text{d}, \gamma=1.5, S=0.3$) scaled by interaction type (write: $1.0$, read: $0.75$) and app affinity ($1.35\times$ boost if app in focus within 15 min).
  - Deduplicated by APFS inode OID and pruned to exactly the top 7 items.
- **Rendering & Private SPIs**:
  - `SPUISFilesBrowseSectionBuilder`: queries `com.apple.spotlight.prototype` `SUIWiderFilesBrowseViewEnabled` (defaults to 5 columns; expands to 7 columns when enabled, matching `displayStyle == 3` horizontal carousel).
  - Data models: `SearchUIHorizontallyScrollingSectionModel` and `SearchUIHorizontallyScrollingCardSectionRowModel`.
  - Item builder: `SPUISFileResultBuilder` generating QuickLook thumbnail badged with associated application icon (`SFAppIconImage`).

### 1.3 Requirement R3: Swift 6 Production Blueprint & Empirical Verification
- **Production Engine (`OmniSpotlightFileSuggestionsEngine`)**:
  - Complete, actor-isolated Swift 6 production blueprint in Section 6.5 complying strictly with `-strict-concurrency=complete`, `.swiftLanguageMode(.v6)`, and Zero Stub Policy.
  - Direct SEGB binary frame reading from `~/Library/Biome/streams/restricted/App.DocumentInteraction/local`, Mach POSIX `getattrlistbulk` / Darwin `fsgetpath` inode resolution, thread-safe `CSQueryStateBox` with `NSLock`, timeout safety, and genuine frecency scoring.
  - Compiled and verified with **0 errors and 0 warnings** under `swiftc -strict-concurrency=complete`.
  - Executed live on macOS 27.2 host discovering 7 live candidate suggestions with **exit code 0** and zero crashes.
- **Live Empirical Verification Probe**:
  - Section 7.1.6 probe script (`probe_spotlight_ranking_suggestions.swift`) executed on live macOS 27.2 host, passing **100% of all 4 checkpoints**.
- **Repository Cleanliness**:
  - Zero modifications to `Sources/` or `Package.swift`.
  - 1,024 unit tests in 102 suites passed with 0 failures (`swift test --no-parallel`).

---

## 2. Logic Chain

1. **Phase 0 (Survey)**: Dispatched 3 parallel Explorers to perform deep binary analysis of `SpotlightServices`, reverse engineer the Files Suggestions subsystem across Biome and `corespotlightd`, and audit the master specification structure.
2. **Phase 1 (Synthesis)**: Worker `worker_master_synthesis` synthesized findings into `docs/spotlight_reverse_engineering.md` (expanding to 3,515 lines).
3. **Gate Iteration 1**: Reviewer 1 approved the 95 constants and arm64e math, and Forensic Auditor confirmed zero repository pollution. However, Reviewer 2, Challenger 1, and Challenger 2 uncovered four concrete defects:
   - `fetchFromRecentsCache()` crashed with `SIGSEGV` due to `@?24` block encoding mismatch.
   - `parseBiomeStreamRecents()` missed Protobuf Tag `0x0a` and `file://` scheme.
   - `fetchCSFilesRecents()` cast to `NSDictionary` instead of `CSSearchableItem`, had an unsynchronized `discovered` array, and hardcoded `frecencyScore: 0.50`.
   - `useWiderBrowseView` unconditionally claimed 7 columns instead of querying `SUIWiderFilesBrowseViewEnabled`.
4. **Remediation Iteration 2**: Worker `worker_remediation_i2` applied all four surgical fixes:
   - Corrected `FetchFunc` block signature and passed `nil, nil`.
   - Expanded Biome tag scanner to Tag `0x0a` and `file://`, extracting 23 live candidates from the host SEGB buffer.
   - Handled `CSSearchableItem`, introduced thread-safe `CSQueryStateBox` with `NSLock` and timeout safety, and computed real frecency scores.
   - Harmonized documentation across Sections 3.9, 4.2, 4.3.A, 4.6, 4.8, 4.9, and 5.4.
5. **Gate Iteration 2**: Five fresh subagents independently re-audited and empirically verified the deliverable:
   - Reviewer 1 (`reviewer_remediation_spec_i2`): **APPROVE**
   - Reviewer 2 (`reviewer_remediation_concurrency_i2`): **APPROVE**
   - Challenger 1 (`challenger_remediation_probe_i2`): **APPROVE**
   - Challenger 2 (`challenger_remediation_stress_i2`): **APPROVE**
   - Forensic Auditor (`auditor_remediation_i2`): **CLEAN**
6. **Gate Verdict**: **PASS** across all criteria.

---

## 3. Caveats

- **macOS Baseline**: Reverse engineered on macOS 27.2 (Darwin 27.2.0 arm64e, Build `26B5091g`). Virtual addresses are specific to the macOS 27.2 dyld shared cache.
- **Wider Browse View Preference**: In production Spotlight, `SPUISFilesBrowseSectionBuilder` defaults to 5 columns unless `"SUIWiderFilesBrowseViewEnabled"` in `"com.apple.spotlight.prototype"` is set to `YES` (which expands it to 7 columns).
- **Zero Production Source Pollution**: In strict accordance with orchestrator constraints, zero production files in `Sources/` or `Package.swift` were edited. All modifications were restricted to `docs/spotlight_reverse_engineering.md` and teamwork metadata folders.

---

## 4. Conclusion

**Gate Result**: **PASS**  
**Deliverable**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Quality**: 100% complete, authentic, mathematically verified, and empirically validated on live macOS 27.2.

---

## 5. Verification Method

To independently verify the deliverable on macOS 27.2:

1. **Verify Swift 6 Strict Concurrency Compilation**:
   ```bash
   swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors -typecheck \
     scripts/verification/blueprints/OmniSpotlightApplicationEngine.swift \
     scripts/verification/blueprints/OmniSpotlightFileEngine.swift \
     scripts/verification/blueprints/OmniSpotlightRankingEngine.swift \
     scripts/verification/blueprints/OmniSpotlightFileSuggestionsEngine.swift
   ```
   *Expected Output*: Exit code `0` (Zero errors, zero warnings).

2. **Verify Live Empirical Probe (Section 7.1.6)**:
   ```bash
   swift /tmp/probe_spotlight_ranking_suggestions.swift
   ```
   *Expected Output*: `PROBE RESULT: ALL VERIFICATIONS PASSED SUCCESSFULLY (macOS 27.2 / Darwin 27.2.0)`.

3. **Verify Suggestions Engine Runtime & Live Biome Candidate Ingestion**:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete \
     scripts/verification/blueprints/OmniSpotlightFileSuggestionsEngine.swift \
     scripts/verification/test_suggestions_engine_flaws.swift -o /tmp/test_suggestions_flaws
   /tmp/test_suggestions_flaws
   ```
   *Expected Output*: Exit code `0`, 0 crashes, live file candidates extracted from `~/Library/Biome/streams/restricted/App.DocumentInteraction/local/*`.

4. **Verify Zero Regressions in Codebase**:
   ```bash
   swift test --no-parallel
   ```
   *Expected Output*: 1,024 unit tests across 102 suites passed with 0 failures.
