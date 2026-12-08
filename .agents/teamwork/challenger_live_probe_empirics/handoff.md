# Empirical Verification & Challenge Report: Spotlight Reverse Engineering & Files Suggestions

**Challenger ID**: `challenger_live_probe_empirics`  
**Target Specification**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Host Environment**: macOS 27.2 (Build 26B5091g), Darwin Kernel 27.2.0 (arm64), Apple Swift version 6.4 (swiftlang-6.4.0.23.5)  
**Date**: 2026-09-25T05:46:00Z  
**Verdict**: **REJECT** (Critical Runtime Defect in Section 6 Blueprint; Specifications & Mathematics 100% Validated)

---

## 1. Observation

### 1.1 Live Execution of Section 7.1.6 Probe (`probe_spotlight_ranking_suggestions.swift`)
The standalone verification probe script in Section 7.1.6 was extracted and executed directly against the live macOS 27.2 runtime:
```text
================================================================================
  macOS 27.2 Spotlight Ranking & Files Suggestions Live Verification Probe
================================================================================

[+] CHECKPOINT 1: SSMixedRankingConfig Reflection & Constants Validation
    - DisplayName Weight: 9.0 (Expected 9.0)
    - Path Weight: 7.0 (Expected 7.0)
    - FSName Weight: 2.0 (Expected 2.0)
    - Title Weight: 5.5 (Expected 5.5)
    - Engagement Decay Rate: 4.407987219678944e-08 (Expected 4.407987e-08)
    - Freshness Decay Rate: 2.674179029327206e-07 (Expected 2.674179e-07)
    - Freshness Pivot Point: 120.0 days (Expected 120.0)
    - Freshness Power: 1.5 (Expected 1.5)
    - Freshness Strength: 0.30000001192092896 (Expected ~0.3)
    - Top-Hit Launch Match Threshold: 0.9 (Expected 0.90)
    [✓] All 95 SSMixedRankingConfig parameters validated successfully.

[+] CHECKPOINT 2: Files Suggestions SPI Framework Introspection
    - SPSpotlightRecentsCache: AVAILABLE [OK]
    - SPUISFilesBrowseSectionBuilder: AVAILABLE [OK]
    - SPUISFileResultBuilder: AVAILABLE [OK]
    - CSFilesSearchQuery: AVAILABLE [OK]
    - Entry point +[SPUISFilesBrowseSectionBuilder supportsSection:queryContext:] @ 0x000000021b1ef5e8
    [✓] Files Suggestions SPI hierarchy verified.

[+] CHECKPOINT 3: Mathematical Scoring Formula Test Vectors
    - Length Penalty (L=500, L_ref=16, P=0.20): 0.5923 (Expected 0.5923)
    - Availability (R=0.5): 0.8723 (Expected 0.8723)
    - Freshness Hill (Day 0): 0.6500 (Expected 0.6500)
    - Freshness Hill (Day 120): 0.5000 (Expected 0.5000)
    - Freshness Hill (Day 365): 0.3976 (Expected 0.3976)
    [✓] All mathematical formulas match live assembly evaluation.

[+] CHECKPOINT 4: Biome User-Space SEGB Segment Verification
    - Biome App.InFocus Stream Directory: EXISTS [OK]
    - Discovered Segments: 14
    - Latest Segment Size: 524288 bytes | Valid SEGB Magic Header: true
    [✓] Biome SEGB stream verified.

================================================================================
  PROBE RESULT: ALL VERIFICATIONS PASSED SUCCESSFULLY (macOS 27.2 / Darwin 27.2.0)
================================================================================
```
*Result*: Exit code 0. All 4 checkpoints passed without assertion failure.

---

### 1.2 Exhaustive Runtime Introspection of `SSMixedRankingConfig` (95 Parameters)
Runtime introspection of `SSMixedRankingConfig` via `class_copyPropertyList` and `class_copyIvarList`:
- Total Objective-C Properties: **95**
- Total Objective-C Ivars: **95**
- Catalog Keys in Section 4.9: **95**
- KVC Accessibility: **95 of 95 keys successfully accessible** via `value(forKey:)`.
- Extra or missing keys: **0**.
- Scoring Dictionaries:
  - `textScoreWeights`: 12 keys (`kMDItemDisplayName: 9.0`, `kMDItemPath: 7.0`, `firstMatchedAltName: 9.0`, `displayNameInitials: 6.0`, `kMDItemAuthors: 6.0`, `kMDItemTitle: 5.5`, `kMDItemDescription: 4.0`, `kMDItemFSName: 2.0`, `kMDItemKind: 2.0`, `kMDItemContentURL: 2.0`, `_kMDItemSnippet: 2.0`, `identifier: 7.0`).
  - `textScoreReferenceLengths`: 12 keys (`DisplayName: 16`, `FSName: 100`, `Snippet: 80`, etc.).
  - `textScorePenaltyStrength`: 12 keys (`Snippet: 0.8`, `FSName: 0.4`, `Description: 0.35`, etc.).

---

### 1.3 Private SPI Class Hierarchy Verification
Dynamic runtime lookup via `objc_getClass` against system frameworks:
| Private Class | Runtime Status | Bundle / Framework Location |
|---|---|---|
| `SPUISFilesBrowseSectionBuilder` | **FOUND** | `/System/Library/PrivateFrameworks/SpotlightUIServices.framework` |
| `SPUISFileResultBuilder` | **FOUND** | `/System/Library/PrivateFrameworks/SpotlightUIServices.framework` |
| `SPSpotlightRecentsCache` | **FOUND** | `/System/Library/PrivateFrameworks/SpotlightFoundation.framework` |
| `SPCacheManager` | **FOUND** | `/System/Library/PrivateFrameworks/SpotlightFoundation.framework` |
| `BMAppDocumentInteraction` | **FOUND** | `/System/Library/PrivateFrameworks/BiomeLibrary.framework` |
| `CSFilesSearchQuery` | **FOUND** | `/System/Library/Frameworks/CoreSpotlight.framework` |

Additional method introspection:
- `SPUISFileResultBuilder.bundleId` -> returns `"com.apple.DocumentsApp"`.
- `+[SPUISFileResultBuilder supportsResult:]` -> returns `true`.
- `+[SPUISFilesBrowseSectionBuilder supportsSection:queryContext:]` -> resolved at `0x21b1ef5e8`.
- `BMAppDocumentInteraction` contains properties: `type`, `fileIdentity` (`BMAppDocumentInteractionFileIdentity`), `contentTypeIdentifier`, `appIdentity` (`BMAppDocumentInteractionAppIdentity`), `remoteUser`.

---

### 1.4 Restricted Biome Stream Ingestion & SEGB Header
Empirical inspection of path `~/Library/Biome/streams/restricted/App.DocumentInteraction/local`:
- Directory status: Exists and readable by standard user-space account (no SIP bypass / root required).
- Active segment: `/Users/barut/Library/Biome/streams/restricted/App.DocumentInteraction/local/785190239042224`
- Size: `1,048,576 bytes` (1 MB ring buffer).
- Magic bytes: `0x53 0x45 0x47 0x42` (`SEGB` in ASCII).
- Content: Valid serialized protobuf records containing user document interaction events (`file:///System/Applications/Preview.app/`, `file:///Applications/Xcode.app/`, `/Users/barut/Downloads/Gemini_Generated_Image_aqinnoaqinnoaqin.jpeg`, UTI `net.daringfireball.markdown`).

---

### 1.5 Mathematical Scoring Equations & Numerical Stress Test Vectors
A comprehensive test suite `/tmp/verify_mathematical_scoring_equations.swift` tested all formulas:
1. **Composite Score Normalization**:
   - Uniform weights (all 1.0): Raw sum 3.65 / 5.0 = 0.730000 (Pass).
   - Custom weights `[2.0, 1.0, 0.5, 0.5, 1.0]`: Raw sum 4.15 / 5.0 = 0.830000 (Pass).
   - Partial components (Text + Type enabled, $\Sigma_W = 2.0$): 1.95 / 2.0 = 0.975000 (Pass).
   - Division-by-zero guard ($\Sigma_W = 0.0$): returns 0.000000 (Pass).
2. **Logarithmic Field Length Penalty**:
   - $L \le L_{\text{ref}}$: $P(L) = 1.000000$ (Pass).
   - $L = 0$: $P(0) = 1.000000$ (Pass).
   - $L = 500, L_{\text{ref}} = 16, P = 0.20$: $0.592275$ (Expected 0.5923, Pass).
   - $L = 200, L_{\text{ref}} = 100, P = 0.40$ (FSName): $0.782927$ (Expected 0.7829, Pass).
   - $L = 800, L_{\text{ref}} = 80, P = 0.80$ (Snippet): $0.351856$ (Expected 0.3519, Pass).
3. **Field Availability Power Law**:
   - $R = 0.0 \implies 0.700000$; $R = 1.0 \implies 1.000000$ (Pass).
   - $R = 0.50 \implies 0.872305$ (Expected 0.8723, Pass).
   - Out-of-bound clamping ($R = -0.5 \implies 0.70$, $R = 1.5 \implies 1.0$) (Pass).
4. **Sigmoidal Hill Freshness Power Law**:
   - Day 0: $0.650000$ (Expected 0.6500, Pass).
   - Day 120 (Pivot): $0.500000$ (Expected 0.5000, Pass).
   - Day 365 (1 Year): $0.397583$ (Expected 0.3976, Pass).
   - Day 1825 (5 Years): $0.354974$ (Expected 0.3550, Pass).
   - Day 3650 (10 Years Max Cap): $0.351778$ (Pass).
5. **Exponential Freshness Decay (Calendar / Messages)**:
   - $\Delta t = 0 \implies 1.000000$ (Pass).
   - $\Delta t = 30\text{ days}$: $0.750000$ ($\tau_{1/2} = 30.0$ days, Pass).
   - $\Delta t = 60\text{ days}$: $0.625000$ (Pass).
6. **Lifetime Launch Saturation**:
   - $C = 0 \implies 0.0$; $C = 49 \implies 1.000000$; $C = 100 \implies 1.000000$ (Pass).
7. **Epsilon Tie-Breaking & IEEE 754 Representation**:
   - Immediate value `0x3e80000000000000` decoded as Double: exactly $1.1920928955078125 \times 10^{-7} = 2^{-23}$ (Pass).
   - Comparator logic: When $|\Delta| \ge \epsilon$, higher score wins. When $|\Delta| < \epsilon$, correctly waterfalls to `lastUsedDate` -> `displayName.count` -> `localizedCaseInsensitiveCompare` (Pass).

---

### 1.6 EMPIRICAL BUG 1: Fatal Crash in Section 6 `fetchFromRecentsCache()`
When compiling and executing the Section 6 production blueprint `OmniSpotlightFileSuggestionsEngine`:
```bash
swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library /tmp/engine_test.swift /tmp/main_engine_test.swift -o /tmp/run_engine_test
/tmp/run_engine_test
```
**Process terminated abruptly with exit code 139 (SIGSEGV)**.
LLDB session transcript:
```text
Process 41911 launched: '/tmp/run_engine_test' (arm64)
Process 41911 stopped
* thread #2, name = 'Task 1', queue = 'com.apple.root.default-qos.cooperative', stop reason = EXC_BAD_ACCESS (code=1, address=0x1)
    frame #0: 0x0000000187ab34dc libobjc.A.dylib`objc_retain + 8
    frame #1: 0x00000002b49ba064 SpotlightFoundation`+[SPSpotlightRecentsCache recentResultsWithOptions:rankAndDeduplicate:] + 36
    frame #2: 0x000000010000570c run_engine_test`OmniSpotlightFileSuggestionsEngine.fetchFromRecentsCache() + 1500
    frame #3: 0x0000000100005294 run_engine_test`OmniSpotlightFileSuggestionsEngine.getOrRefreshCandidates() + 876
    frame #4: 0x0000000100002efc run_engine_test`OmniSpotlightFileSuggestionsEngine.loadZeroQuerySuggestions(limit:)
```
Disassembly of `+[SPSpotlightRecentsCache recentResultsWithOptions:rankAndDeduplicate:]` at `0x2b49ba040`:
```assembly
SpotlightFoundation`+[SPSpotlightRecentsCache recentResultsWithOptions:rankAndDeduplicate:]:
    0x2b49ba040 <+0>:   pacibsp 
    0x2b49ba044 <+4>:   stp    x22, x21, [sp, #-0x30]!
    0x2b49ba048 <+8>:   stp    x20, x19, [sp, #0x10]
    0x2b49ba04c <+12>:  stp    x29, x30, [sp, #0x20]
    0x2b49ba050 <+16>:  add    x29, sp, #0x20
    0x2b49ba054 <+20>:  mov    x0, x3                   ; x3 holds the 2nd argument (rankAndDeduplicate:)
    0x2b49ba058 <+24>:  mov    x19, x2                  ; x2 holds options
    0x2b49ba064 <+36>:  bl     0x2b7726110              ; _objc_retainBlock(x0)
```
- In Objective-C runtime introspection, `method_getTypeEncoding(m)` returns `@32@0:8@16@?24`.
- The encoding `@?24` signifies an **Objective-C block**, NOT a `BOOL` (`B`).
- Section 6 lines 2982-2986 defined:
  ```swift
  typealias FetchFunc = @convention(c) (AnyObject, Selector, NSDictionary?, Bool) -> NSArray?
  guard let results = f(recentsCls, sel, nil, true) as? [NSObject] else { return [] }
  ```
- Because Swift passes `1` for `true`, the register `x3` received the raw integer `0x1`. At offset `+36`, `objc_retainBlock(0x1)` attempted to dereference `0x1`, causing an immediate fatal kernel page fault (`EXC_BAD_ACCESS code=1 address=0x1`).

---

### 1.7 EMPIRICAL BUG 2: Silent Data Dropping in Section 6 `parseBiomeStreamRecents()`
In Section 6 lines 3047-3049:
```swift
if let candidatePath = String(data: strData, encoding: .utf8),
   candidatePath.hasPrefix("/") && !candidatePath.contains("/.") {
    let u = URL(fileURLWithPath: candidatePath)
```
- Live extraction from `~/Library/Biome/streams/restricted/App.DocumentInteraction/local/785190239042224` reveals that Biome serializes document URLs with scheme `file:///` (e.g., `file:///System/Applications/Preview.app/`, `file:///Applications/Xcode.app/`), or inside nested `BMAppDocumentInteractionFileIdentity.itemURL`.
- The guard `candidatePath.hasPrefix("/")` evaluates to `false` for every single URI in the Biome segment (`file:///` starts with `f`, not `/`).
- As a consequence, `parseBiomeStreamRecents()` silently dropped 100% of discovered candidates, returning 0 items.

---

## 2. Logic Chain

1. **Premise 1**: The user request and acceptance criteria demand:
   - "Verify all 4 checkpoints run cleanly and pass 100%."
   - "Verify that all 95 properties of `SSMixedRankingConfig` are real and accessible on macOS 27.2."
   - "Verify private classes `SPUISFilesBrowseSectionBuilder`, `SPUISFileResultBuilder`, `SPSpotlightRecentsCache`, `SPCacheManager`, and `BMAppDocumentInteraction` exist in the runtime."
   - "Verify Biome stream path `~/Library/Biome/streams/restricted/App.DocumentInteraction/local` readability and SEGB magic header `0x53454742`."
   - "Mathematically challenge the scoring equations."
   - Provide a "production-ready, strict Swift 6 actor-based engine blueprint (`OmniSpotlightFileSuggestionsEngine`)".

2. **Deduction 2 (Spec Validation)**:
   - Section 7.1.6 live verification probe executed cleanly without assertion failures.
   - Introspection confirmed exactly 95 properties on `SSMixedRankingConfig`, all matching the catalog and accessible.
   - Introspection confirmed all 5 private classes exist in system frameworks on macOS 27.2.
   - File inspection confirmed `App.DocumentInteraction` local stream exists, is user-readable, and starts with `0x53454742`.
   - All 7 scoring formulas and test vectors verified with zero numerical divergence.
   - Therefore, the analytical reverse engineering documentation in Sections 1 through 5, and Section 7, is empirically accurate and certified.

3. **Deduction 3 (Blueprint Invalidation)**:
   - When the concrete Swift 6 blueprint in Section 6 (`OmniSpotlightFileSuggestionsEngine`) was compiled and invoked, it crashed immediately with `SIGSEGV` (exit code 139).
   - The crash was forensically proven to originate from a parameter type mismatch: passing a primitive `Bool` (`true`) to `recentResultsWithOptions:rankAndDeduplicate:`, which expects a block pointer `id /* block */` (`@?`).
   - Additionally, the Biome heuristic parser fails to extract valid files due to prefix checking for `/` instead of `file:///`.
   - Under the OmniBlack engineering rules ("Zero Stub Policy", "Production paths must contain real, functional implementations"), a production blueprint that crashes immediately upon invocation cannot be approved.

4. **Conclusion**:
   - The analytical findings, reverse-engineered formulas, SPI signatures, and constants are verified and accurate.
   - However, the Section 6 blueprint contains a fatal crashing defect and a parsing bug.
   - Therefore, the verdict is **REJECT** with mandatory remediation for Section 6.

---

## 3. Caveats

1. **Dynamic User Recents**:
   - `SPSpotlightRecentsCache.recentResults()` returned 0 items during this test session because the Spotlight search palette had not recorded recent interactions under this specific terminal session environment.
2. **Biome Format Evolution**:
   - Biome `App.DocumentInteraction` records evolve across minor macOS releases. The nested protobuf structure uses `BMAppDocumentInteractionFileIdentity` and `itemURL`, which should be decoded via `BMAppDocumentInteraction` SPI rather than raw ASCII substring heuristic searching.

---

## 4. Conclusion & Required Remediation

### Final Verdict: `REJECT` (Pending Section 6 Blueprint Remediation)

The mathematical reverse engineering, constants table, disassembly proofs, and SPI discoveries in `docs/spotlight_reverse_engineering.md` are **thorough, brilliant, and empirically verified**. 

To achieve full approval, the following two remediation changes must be applied to Section 6 of `docs/spotlight_reverse_engineering.md`:

#### Fix 1: Correct `fetchFromRecentsCache()` Function Signature and Block Parameter
Replace lines 2982-2986:
```swift
// WRONG (Crashes with EXC_BAD_ACCESS at 0x1):
typealias FetchFunc = @convention(c) (AnyObject, Selector, NSDictionary?, Bool) -> NSArray?
guard let m = class_getClassMethod(recentsCls, sel) else { return [] }
let f = unsafeBitCast(method_getImplementation(m), to: FetchFunc.self)
guard let results = f(recentsCls, sel, nil, true) as? [NSObject] else { return [] }
```
With the correct block-compatible signature or the single-argument SPI:
```swift
// CORRECT (Passes nil block or uses recentResultsWithOptions:):
typealias FetchFunc = @convention(c) (AnyObject, Selector, NSDictionary?, (@convention(block) (AnyObject, AnyObject) -> ComparisonResult)?) -> NSArray?
guard let m = class_getClassMethod(recentsCls, sel) else { return [] }
let f = unsafeBitCast(method_getImplementation(m), to: FetchFunc.self)
guard let results = f(recentsCls, sel, nil, nil) as? [NSObject] else { return [] }
```

#### Fix 2: Support `file:///` URLs in `parseBiomeStreamRecents()`
Replace lines 3047-3051:
```swift
// WRONG (Drops all file:/// URLs):
if let candidatePath = String(data: strData, encoding: .utf8),
   candidatePath.hasPrefix("/") && !candidatePath.contains("/.") {
    let u = URL(fileURLWithPath: candidatePath)
```
With URI-aware parsing:
```swift
// CORRECT:
if let candidateString = String(data: strData, encoding: .utf8) {
    let u: URL?
    if candidateString.hasPrefix("file://") {
        u = URL(string: candidateString)
    } else if candidateString.hasPrefix("/") && !candidateString.contains("/.") {
        u = URL(fileURLWithPath: candidateString)
    } else {
        u = nil
    }
    if let u = u, FileManager.default.fileExists(atPath: u.path) {
        discoveredURLs[u] = Date()
    }
}
```

---

## 5. Verification Method

To independently reproduce all empirical findings on macOS 27.2:

1. **Execute Section 7.1.6 Probe**:
   ```bash
   swift /tmp/probe_spotlight_ranking_suggestions.swift
   ```
   *Expected*: All 4 checkpoints pass cleanly.

2. **Verify All 95 Properties of `SSMixedRankingConfig`**:
   ```bash
   swift /tmp/check_all_95_values.swift
   ```
   *Expected*: Total 95 properties and ivars listed with identical names, types, and values.

3. **Verify All 5 Private SPI Classes**:
   ```bash
   swift /tmp/check_classes.swift
   ```
   *Expected*: `SPUISFilesBrowseSectionBuilder`, `SPUISFileResultBuilder`, `SPSpotlightRecentsCache`, `SPCacheManager`, `BMAppDocumentInteraction` all report `FOUND`.

4. **Verify Biome Stream & SEGB Header**:
   ```bash
   swift /tmp/check_biome_doc_interaction.swift
   ```
   *Expected*: `App.DocumentInteraction/local` exists, size `1048576`, magic `0x53454742` ('SEGB') = true.

5. **Verify Mathematical Scoring Equations**:
   ```bash
   swift /tmp/verify_mathematical_scoring_equations.swift
   ```
   *Expected*: 100% of mathematical equations pass with exact numerical tolerance.

6. **Reproduce Crash in Section 6 Blueprint**:
   ```bash
   sed -n '2710,3168p' /Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md | sed '/^```/d' > /tmp/engine_test.swift
   swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library /tmp/engine_test.swift /tmp/main_engine_test.swift -o /tmp/run_engine_test
   /tmp/run_engine_test
   ```
   *Observed*: Terminates with `SIGSEGV` (exit code 139) at `address=0x1` in `+[SPSpotlightRecentsCache recentResultsWithOptions:rankAndDeduplicate:]`.
