# Technical & Harmonization Audit Report: Gate Iteration 2

**Reviewer**: Reviewer 1 (`reviewer_remediation_spec_i2`)  
**Roles**: reviewer, critic  
**Target Specification**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Host Target Platform**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build 26B5091g)  
**Verdict**: **APPROVE**  

---

## 1. Observation

Direct, empirical observations and independent validations were conducted on macOS 27.2 across Objective-C runtime introspection, arm64e disassembly, live preference checks, and Swift 6 compiler executions:

### 1.1 Harmonization Item 1: Section 4.2 Composite Normalization Divisor $\Sigma_W$
- **Location in Spec**: Lines 978–988 in `docs/spotlight_reverse_engineering.md`.
- **Text & Equations Observed**:
  $$\Sigma_W = \sum_{k \in \{\text{text}, \text{eng}, \text{fresh}, \text{ctx}, \text{type}\}} I_k \cdot w_k$$
  $$S_{\text{raw}} = \sum_{k \in \{\text{text}, \text{eng}, \text{fresh}, \text{ctx}, \text{type}\}} I_k \cdot w_k S_k$$
  $$S_{\text{composite}} = \begin{cases} \frac{S_{\text{raw}}}{\Sigma_W} & \text{if } \Sigma_W > 0.0 \\ S_{\text{raw}} & \text{if } \Sigma_W \le 0.0 \end{cases}$$
- **Disassembly Cross-Reference**: Confirmed in Section 4.11.1 at virtual address `0x1cf1bdf8c` (`fcmp s8, #0.0`), `0x1cf1bdf90` (`b.le 0x1cf1bdfa8`), and `0x1cf1bdf9c` (`fdiv s0, s0, s8`).

### 1.2 Harmonization Item 2: Section 4.3.A Key `identifier` (Weight 7.0)
- **Location in Spec**: Line 1001 in `docs/spotlight_reverse_engineering.md`:
  `| identifier | 7.0 | Target item identifier / alias key |`
- **Host Runtime Introspection**:
  Executed dynamic reflection on `[SSMixedRankingConfig textScoreWeights]`:
  `weights["identifier"]` returned `7` (alongside `kMDItemPath: 7`, `kMDItemDisplayName: 9`, `firstMatchedAltName: 9`, `displayNameInitials: 6`, `kMDItemAuthors: 6`, `kMDItemTitle: 5.5`, `kMDItemDescription: 4`, `kMDItemFSName: 2`).

### 1.3 Harmonization Item 3: Section 4.6.A 5.0-Year (1,825 Days) Hill Recency Cap
- **Location in Spec**: Lines 1106–1123, 1391–1396, 1649–1650, 2662, 3252, 3511 in `docs/spotlight_reverse_engineering.md`.
- **Equations Observed**:
  $$\text{Days} = \min\left(1825.0, \; \max\left(0.0, \; \left\lfloor\frac{\Delta t}{86400.0}\right\rfloor\right)\right)$$
  - $\text{Days} \ge 1825$: $H(1825) \approx 0.01658 \implies S_{\text{fresh}} \approx 0.355$.
  - Range strictly bounded in $[0.354974, 0.650000]$.
- **Disassembly Cross-Reference**: Section 4.11.4 at `0x1cf1c01b4` (`ldr d1, [x8, #0x610] ; constant 1825.0`) and `0x1cf1c01b8` (`fminnm d0, d0, d1`).

### 1.4 Harmonization Item 4: Section 4.6.B Mode 3 Formula $0.50 \cdot \exp(-\lambda \Delta t) + 0.50$
- **Location in Spec**: Line 1127 and Line 1399 in `docs/spotlight_reverse_engineering.md`:
  $$S_{\text{fresh}} = 0.50 \cdot \exp\left(-\lambda_{\text{fresh}} \cdot \Delta t\right) + 0.50$$
  where $\lambda_{\text{fresh}} = 2.674179 \times 10^{-7} \text{ s}^{-1}$ ($\tau_{1/2} \approx 30.0\text{ days}$), with range $[0.50, 1.00]$.
- **Disassembly Cross-Reference**: Section 4.11.4 at `0x1cf1c016c` (`fmadd d9, d0, d1, d1 ; 0.5 * exp(-lambda * delta_t) + 0.5`).

### 1.5 Harmonization Item 5: Section 4.8 Exact Machine Epsilon $\epsilon=2^{-23}$ Tie-Breaking
- **Location in Spec**: Lines 1188–1192, 1413–1415, 1689–1690, 2725–2728 in `docs/spotlight_reverse_engineering.md`:
  $$\epsilon = 2^{-23} \approx 1.1920928955078125 \times 10^{-7} \quad (\texttt{0x3e80000000000000})$$
  Evaluated via `fcmp d8, d0` against $\epsilon$. Float ties ($\Delta < \epsilon$) fall through to `kMDItemLastUsedDate`, display name length, and alphabetical order.

### 1.6 Harmonization Item 6: Section 4.9 Pipe Escaping for `removeCharsTitle`
- **Location in Spec**: Line 1265 in `docs/spotlight_reverse_engineering.md`:
  `| removeCharsTitle | "&#124;/\:. -()~*&_" | NSCharacterSet | Tokenizer | Punctuation character set stripped from titles |`
  Table syntax is valid with exactly 5 columns, preventing column delimiter breakage.

### 1.7 Task Item 2: Section 3.9.5 and Section 5.4 `useWiderBrowseView` Documentation
- **Location in Spec**:
  - Section 3.9.5 (Lines 850–889): Verbatim arm64e disassembly of `+[SPUISFilesBrowseSectionBuilder useWiderBrowseView]` at `0x213b4757c` in `SpotlightUIServices`. Documents querying suite `"com.apple.spotlight.prototype"`, key `"SUIWiderFilesBrowseViewEnabled"`, defaulting to `NO` (5 columns) and returning `YES` (7 columns) when enabled.
  - Section 5.4 (Line 1882): Header declaration `+ (BOOL)useWiderBrowseView;`.
- **Live OS Verification**:
  Executed dynamic test on host macOS 27.2:
  - Default: `useWiderBrowseView == false` (5 columns).
  - With `SUIWiderFilesBrowseViewEnabled = true`: `useWiderBrowseView == true` (7 columns).
  - After reset: `useWiderBrowseView == false`.

### 1.8 Task Item 3: Section 5.4 SPI Declarations
- **`+deleteAllRecentResults`**: Declared at line 1936 in `SPSpotlightRecentsCache.h`. Verified on host via `class_getClassMethod` with encoding `v16@0:8`.
- **`recentResultsWithOptions:rankAndDeduplicate:`**: Declared at line 1928 with `(NSComparisonResult (^ _Nullable)(id item1, id item2))comparator`. Verified on host with encoding `@32@0:8@16@?24`.
- **`SPUISFileResultBuilder`**: All properties (`lastUsedDate`, `fileProviderDomainId`, `name`, `modificationDate`, `creationDate`, `contentType`, `kind`, `thumbnailURL`, `sizeInBytes`, `pageCount`, `isFolder`, `fileProviderId`) and methods (`buildThumbnail`, `buildCompactCardSection`, `buildBadgingImageWithThumbnail:`, `buildAppTopHitEntityCardSection`) verified against live runtime.

### 1.9 Swift 6 Compilation & Runtime Test Execution
- **Strict Concurrency Typecheck**:
  `swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors -typecheck scripts/verification/blueprints/*.swift` passed with **exit code 0 (0 warnings, 0 errors)**.
- **Suggestions Engine Flaw Test**:
  `scripts/verification/test_suggestions_engine_flaws.swift` compiled and executed with **exit code 0**, discovering 7 live file suggestions from Biome with zero crashes (`SIGSEGV` resolved).
- **Project Test Suite**:
  `swift test` completed with **1024 tests in 102 suites passed (exit code 0)**.
- **Section 7.1.6 Probe**:
  Executed `/tmp/probe_spotlight_ranking_suggestions.swift`: **100% of 4 checkpoints passed**.

---

## 2. Logic Chain

1. **Premise 1 (Completeness of Harmonization)**:
   - Reviewer 1 previously flagged 6 specific formula and table discrepancies (normalization divisor $\Sigma_W$, `identifier` field weight 7.0, 5.0-year Hill cap, Mode 3 formula, machine epsilon $\epsilon=2^{-23}$, and pipe escaping in `removeCharsTitle`).
   - Observations 1.1 through 1.6 confirm that all 6 items are accurately reflected in `docs/spotlight_reverse_engineering.md` and match the decompiled arm64e disassembly and runtime dictionaries.
2. **Premise 2 (Files Suggestions SPI & Preference Grounding)**:
   - Observation 1.7 proves that `+[SPUISFilesBrowseSectionBuilder useWiderBrowseView]` correctly details the prototype preference key `SUIWiderFilesBrowseViewEnabled`, and live testing confirms its dynamic behavior.
   - Observation 1.8 confirms that `SPSpotlightRecentsCache` and `SPUISFileResultBuilder` SPI declarations in Section 5.4 match the exact runtime signatures and property types.
3. **Premise 3 (Integrity & Anti-Cheating)**:
   - The implementations in `scripts/verification/blueprints/` and `docs/spotlight_reverse_engineering.md` read real system data (Biome SEGB streams, CoreSpotlight queries, Objective-C runtime).
   - There are zero hardcoded test fixtures, zero dummy stubs, and zero shortcuts.
4. **Conclusion**:
   - The specification is cohesive, empirically accurate, mathematically sound, and fully verified on macOS 27.2. The review verdict is **APPROVE**.

---

## 3. Caveats

- **Host User Biome Data**: Biome ingestion requires active file access history in `~/Library/Biome/streams/restricted/App.DocumentInteraction/local/`. On freshly installed or sanitized headless CI nodes without user activity, the stream may have zero segments, in which case `parseBiomeStreamRecents()` safely returns empty (`[]`) without errors.
- **Dynamic Linker Relocations**: Absolute virtual addresses in the dyld shared cache are specific to macOS 27.2 Build 26B5091g; future point updates may shift offsets, though symbol names and relative instruction offsets will remain stable.

---

## 4. Conclusion

All 6 harmonization requirements, prototype preference documentation, and SPI declarations have been successfully implemented and verified. The master specification in `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` is certified accurate and production-ready.

**Final Verdict**: **APPROVE**

---

## 5. Verification Method

To independently reproduce and verify this audit on macOS 27.2:

```bash
# 1. Typecheck all Swift 6 blueprints under complete strict concurrency
swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors -typecheck \
  scripts/verification/blueprints/OmniSpotlightApplicationEngine.swift \
  scripts/verification/blueprints/OmniSpotlightFileEngine.swift \
  scripts/verification/blueprints/OmniSpotlightRankingEngine.swift \
  scripts/verification/blueprints/OmniSpotlightFileSuggestionsEngine.swift

# 2. Compile and run suggestions engine live probe
swiftc -swift-version 6 -strict-concurrency=complete \
  scripts/verification/blueprints/OmniSpotlightFileSuggestionsEngine.swift \
  scripts/verification/test_suggestions_engine_flaws.swift -o /tmp/test_suggestions_flaws
/tmp/test_suggestions_flaws

# 3. Execute live empirical verification probe (Section 7.1.6)
swift /tmp/probe_spotlight_ranking_suggestions.swift

# 4. Verify full project test suite
swift test
```

---

## Review Summary

**Verdict**: **APPROVE**

### Verified Claims

| Claim | Verification Method | Status |
|---|---|---|
| Section 4.2 composite normalization divisor $\Sigma_W$ | Checked lines 978–988 and arm64e disassembly at `0x1cf1bdf8c` | **PASS** |
| Section 4.3.A `identifier` weight 7.0 | Checked line 1001 and reflected `SSMixedRankingConfig.textScoreWeights` | **PASS** |
| Section 4.6.A 5.0-year Hill recency cap | Checked lines 1106–1123, 1649–1650, 2662, 3252, 3511 | **PASS** |
| Section 4.6.B Mode 3 exponential freshness formula | Checked lines 1127, 1399, and disassembly at `0x1cf1c016c` | **PASS** |
| Section 4.8 machine epsilon $\epsilon=2^{-23}$ tie-breaking | Checked lines 1189, 1413, 1689, 2727 and test vectors | **PASS** |
| Section 4.9 pipe escaping for `removeCharsTitle` | Checked line 1265 markdown formatting | **PASS** |
| Section 3.9.5 / 5.4 `useWiderBrowseView` preference | Checked lines 858–889, 1882 and toggled live `NSUserDefaults` | **PASS** |
| Section 5.4 SPI declarations (`+deleteAllRecentResults`, etc.) | Checked lines 1888–1936 and reflected runtime selectors/properties | **PASS** |
| Swift 6 Strict Concurrency Compliance | `swiftc -strict-concurrency=complete -warnings-as-errors` | **PASS** |
| Zero-stub & anti-cheating compliance | Live execution against Biome stream & CoreSpotlight | **PASS** |

### Coverage Gaps
- None. All requested areas thoroughly explored and empirically verified.

### Unverified Items
- None.

---

## Adversarial Challenge Summary

**Overall risk assessment**: **LOW**

### Challenges Evaluated & Stress Test Results

1. **`fetchFromRecentsCache` ABI Memory Corruption**:
   - *Attack scenario*: In Objective-C ABI, passing a non-block scalar `0x1` to an argument typed `@?` triggers `_objc_retainBlock(0x1)` $\to$ `EXC_BAD_ACCESS`.
   - *Defense verification*: Passing `nil` block pointer complies with the ABI and defaults cleanly without crash. Tested with exit code 0.
2. **Biome SEGB Binary Buffer Deserialization**:
   - *Attack scenario*: Corrupt protobuf payload or non-URL string causes buffer overrun or bogus path allocation.
   - *Defense verification*: Strict length bounds (`strLen > 10 && strLen < 256 && offset + 2 + strLen <= length`), prefix validation (`file://` or POSIX `/`), and on-disk verification (`FileManager.default.fileExists`) completely neutralize malformed inputs.
3. **CoreSpotlight Query Concurrency & Leak**:
   - *Attack scenario*: Asynchronous block invocations racing with actor continuation or daemon failure causing hang.
   - *Defense verification*: `CSQueryStateBox` guarded by `NSLock` with single-shot resumption flag and a 2.0-second timeout task ensures thread safety and zero hanging continuations.
4. **Integrity Violation Check**:
   - Verified that no hardcoded test results, facade stubs, or simulated shortcuts exist in the blueprints or specifications.
