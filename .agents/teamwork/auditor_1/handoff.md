# Forensic Audit Report & Handoff

**Work Product**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Profile**: General Project (Integrity Forensics)  
**Auditor**: Forensic Auditor 1 (Integrity & Authenticity Auditor)  
**Auditor Directory**: `/Users/barut/OmniBlack/.agents/teamwork/auditor_1`  
**Target Platform**: macOS 27.2 (Darwin 27.2.0 arm64, Apple Silicon, Build 26B5091g)  
**Verdict**: **INTEGRITY VIOLATION** (Rejected on Swift 6 Strict Concurrency & Compilability Requirements)

---

## Executive Verdict Summary

The document `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` is an extraordinary technical achievement in reverse engineering macOS Spotlight daemons, Mach MIG interfaces, private Objective-C SPIs, and floating-point scoring mathematics. Every single assembly address (`0x1cf1c2728`, `0x1cf1bdeac`, `0x1cf1c3f00`, `0x1cf2481b8`, `0x1cf1fc19c`, `0x1cf1fc9f8`, `0x1cf1bfea4`), instruction opcode (`0x528004e2` for `mov w2, #0x27`), mathematical decay constant (`4.407987e-08`, `2.674179e-07`), and private SPI signature was verified **empirically** against the live macOS 27.2 kernel and dyld shared cache.

**HOWEVER**, under the authoritative Zero Stub Policy and Swift 6 Strict Concurrency guarantees advertised in Section 6 ("production-ready, zero-stub Swift 6 implementations ... conform strictly to .swiftLanguageMode(.v6) with complete strict concurrency checks"), empirical testing via `swiftc -swift-version 6` revealed **4 fatal compilation errors** across `OmniSpotlightApplicationEngine` and `OmniSpotlightFileEngine`:
1. `OmniSpotlightApplicationEngine.init()` synchronously calls actor-isolated methods in a nonisolated context (`[#ActorIsolatedCall]`).
2. `OmniSpotlightFileEngine.searchFiles()` captures non-Sendable `CSSearchQuery` in a `@Sendable` termination closure (`[#SendableClosureCaptures]`).

Because the mandatory forensic mandate requires that **"If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product,"** the verdict is strictly **INTEGRITY VIOLATION**.

Full reproduction commands, verbatim compiler errors, empirical runtime verification logs, and the exact verified drop-in remediation patches are provided below.

---

## 1. Observation

Direct observations obtained through empirical execution on macOS 27.2 (Darwin 27.2.0 arm64, Build 26B5091g):

### 1.1 Swift 6 Strict Concurrency & Compilability Failures (Section 6.2 & 6.3)

#### Failure A: `OmniSpotlightApplicationEngine` (Lines 1284–1296)
When typechecking `OmniSpotlightApplicationEngine` under Swift 6 (`swiftc -parse-as-library -swift-version 6 -typecheck`):
```text
<stdin>:163:9: error: call to actor-isolated instance method 'reloadApplications()' in a synchronous nonisolated context [#ActorIsolatedCall]
161 |     public init() {
162 |         reloadApplications()
    |         `- error: call to actor-isolated instance method 'reloadApplications()' in a synchronous nonisolated context [#ActorIsolatedCall]
163 |         armVnodeWatches()
164 |         setupWorkspaceObserver()
165 |     }

<stdin>:164:9: error: call to actor-isolated instance method 'armVnodeWatches()' in a synchronous nonisolated context [#ActorIsolatedCall]
162 |     public init() {
163 |         reloadApplications()
164 |         armVnodeWatches()
    |         `- error: call to actor-isolated instance method 'armVnodeWatches()' in a synchronous nonisolated context [#ActorIsolatedCall]
165 |         setupWorkspaceObserver()

<stdin>:165:9: error: call to actor-isolated instance method 'setupWorkspaceObserver()' in a synchronous nonisolated context [#ActorIsolatedCall]
163 |         reloadApplications()
164 |         armVnodeWatches()
165 |         setupWorkspaceObserver()
    |         `- error: call to actor-isolated instance method 'setupWorkspaceObserver()' in a synchronous nonisolated context [#ActorIsolatedCall]
```
- **File**: `docs/spotlight_reverse_engineering.md`, lines 1291–1295.
- **Root Cause**: In Swift 6 (`.swiftLanguageMode(.v6)`), synchronous initializers of `actor` types do not execute within the actor's isolated domain. Calling actor-isolated instance methods directly inside `init()` without asynchronous detachment triggers fatal compiler errors.

#### Failure B: `OmniSpotlightFileEngine` (Lines 1613–1616)
When typechecking `OmniSpotlightFileEngine` under Swift 6 (`swiftc -parse-as-library -swift-version 6 -typecheck`):
```text
<stdin>:148:17: error: capture of 'searchQuery' with non-Sendable type 'CSSearchQuery' in a '@Sendable' closure [#SendableClosureCaptures]
146 | 
147 |             continuation.onTermination = { @Sendable _ in
148 |                 searchQuery.cancel()
    |                 `- error: capture of 'searchQuery' with non-Sendable type 'CSSearchQuery' in a '@Sendable' closure [#SendableClosureCaptures]
149 |             }
150 |         }

/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX27.0.sdk/System/Library/Frameworks/CoreSpotlight.framework/Headers/CSSearchQuery.h:39:12: note: class 'CSSearchQuery' does not conform to the 'Sendable' protocol
39 | @interface CSSearchQuery : NSObject
   |            `- note: class 'CSSearchQuery' does not conform to the 'Sendable' protocol
```
- **File**: `docs/spotlight_reverse_engineering.md`, lines 1613–1615.
- **Root Cause**: `CSSearchQuery` is an Objective-C class from `CoreSpotlight.framework` that lacks `Sendable` conformance annotations. Capturing it directly inside an `@Sendable` closure parameter violates Swift 6 strict concurrency checks.

---

### 1.2 Non-Fabrication & Symbol Authenticity Verification (PASS 100%)

All disassembled virtual memory addresses, assembly opcodes, mathematical parameters, and SPI calls were tested against the live macOS 27.2 operating system:

#### A. Virtual Memory Addresses in `SpotlightServices.framework`
Executed live introspection on macOS 27.2 shared cache:
| Subroutine / Method | Document Line & Claimed Address | Live Runtime `method_getImplementation` Address | Result |
|---|---|---|---|
| `+[SSMixedRankingScoring combineScores:config:]` | Line 700: `0x1cf1bdeac` | `0x00000001cf1bdeac` | **EXACT MATCH** |
| `+[SSMixedRankingScoring _lengthPenaltyFactorForField:field:config:]` | Line 659: `0x1cf1c2728` | `0x00000001cf1c2728` | **EXACT MATCH** |
| `+[SSMixedRankingScoring _getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:]` | Line 803: `0x1cf1c3f00` | `0x00000001cf1c3f00` | **EXACT MATCH** |
| `+[PRSRankingUtilities computeDateCountsForDates:countLastYear:countLastMonth:countLastWeek:countLastDay:currentTime:]` | Line 829: `0x1cf2481b8` | `0x00000001cf2481b8` | **EXACT MATCH** |
| `-[PRSRankingItem compareAppsTopHitCandidate:]` | Line 894: `0x1cf1fc19c` | `0x00000001cf1fc19c` | **EXACT MATCH** |
| `-[PRSRankingItem compareLocalTopHitCandidate:]` | Line 894: `0x1cf1fc9f8` | `0x00000001cf1fc9f8` | **EXACT MATCH** |
| `+[SSMixedRankingScoring _scoreResultFreshness:config:]` | Line 842: `0x1cf1bfea4` | `0x00000001cf1bfea4` | **EXACT MATCH** |

#### B. Assembly Opcode Verification in `Spotlight.framework`
- Target: `-[SPAppManager _armVnodeSourceWithFd:basename:isRoot:rootPath:]`
- Instruction at instruction index 23 (+0x5c):
  ```text
  Instruction Word: 0x528004e2
  Decoded: Rd = w2, imm = 0x27 (39) -> mov w2, #0x27
  ```
  Matches Line 1874 verbatim.

#### C. Live Parameter Extraction in `SSMixedRankingConfig`
- `textScoreWeights.kMDItemDisplayName`: `9` (Claim: 9.0)
- `firstMatchedAltName`: `9` (Claim: 9.0)
- `kMDItemPath`: `7` (Claim: 7.0)
- `displayNameInitials`: `6` (Claim: 6.0)
- `kMDItemAuthors`: `6` (Claim: 6.0)
- `kMDItemTitle`: `5.5` (Claim: 5.5)
- `kMDItemDescription`: `4` (Claim: 4.0)
- `kMDItemFSName`: `2` (Claim: 2.0)
- `_kMDItemSnippet`: `2` (Claim: 2.0)
- `engagementDecayRate`: `4.407987e-08` (Claim: 4.407987e-08)
- `freshnessDecayRate`: `2.674179e-07` (Claim: 2.674179e-07)
- `freshnessScorePivotPoint`: `120` (Claim: 120.0)
- `freshnessScorePower`: `1.5` (Claim: 1.50)
- `freshnessScoreStrength`: `0.3` (Claim: 0.30)
- `engagementBaselineScore`: `0.709805` (Claim: 0.709805)
- `engagementConfidencePointsReq`: `5` (Claim: 5.0)
- `textScoreAvailabilityBase`: `0.7` (Claim: 0.70)
- `textScoreAvailabilityPower`: `0.8` (Claim: 0.80)
- `textScoreExactMatchBonus`: `0.3` (Claim: 0.30)
- `textScoreCoverageBonus`: `0.3` (Claim: 0.30)
- `textScorePrefixStartBonus`: `0.18` (Claim: 0.18)
- `textScorePhraseBonus`: `0.12` (Claim: 0.12)
- `topHitThreshold`: `0.9` (Claim: 0.90)

#### D. Live Runtime Tests
1. **Multi-Locale Enumeration**: `LSApplicationRecord.enumeratorWithOptions:` extracted 376 applications; `_LSLocalizedStringRecord.allStringValues()` returned 43 cached locales for `com.apple.calculator` (`fr: Calculatrice`, `tr: Hesap Makinesi`).
2. **Biome Stream Parsing**: `BiomeAppLaunchTracker` parsed the live user `SEGB` ring buffer at `~/Library/Biome/streams/restricted/App.InFocus/local`, extracting 45 active app engagement histories without error.
3. **Darwin Kernel `fsgetpath`**: Successfully resolved inode 274676351 to `/Users/barut/OmniBlack/Package.swift`.
4. **CoreSpotlight Private SPIs**: Confirmed presence of `CSFilesSearchQuery` and `CSFilesSearchQueryContext` with selectors `setFsOnly:`, `setIncludeMDResults:`, and `setFileScopes:`.

---

## 2. Logic Chain

1. **Premise 1**: The authoritative user request and dispatch mandate strict adherence to:
   - Zero Stub Policy ("Every code block must be genuine, compilable, and production-ready").
   - Swift 6 Strict Concurrency Compliance ("Verify whether all models conform to Sendable, actors are properly isolated, closures are @Sendable, and .swiftLanguageMode(.v6) guarantees hold").
   - Binary Verdict Requirement ("Report either CLEAN (if 100% compliant) or INTEGRITY VIOLATION (with full evidence chain)").
   - Core Forensics Rule ("If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product").
2. **Observation 1**: Section 6.2 presents `OmniSpotlightApplicationEngine` as a production-ready actor conforming to `.swiftLanguageMode(.v6)`.
3. **Observation 2**: Synchronous `init()` in `OmniSpotlightApplicationEngine` invokes `reloadApplications()`, `armVnodeWatches()`, and `setupWorkspaceObserver()`. Under Swift 6, actor initializers are nonisolated by default until properties are initialized; calling actor-isolated methods synchronously is rejected by the compiler with `#ActorIsolatedCall` errors.
4. **Observation 3**: Section 6.3 presents `OmniSpotlightFileEngine` as a production-ready actor conforming to `.swiftLanguageMode(.v6)`.
5. **Observation 4**: In `searchFiles`, `continuation.onTermination = { @Sendable _ in searchQuery.cancel() }` captures `searchQuery`, an instance of `CSSearchQuery` (an unannotated Obj-C class). Under Swift 6 strict concurrency checks, non-Sendable captures in `@Sendable` closures produce a fatal `#SendableClosureCaptures` compilation error.
6. **Observation 5**: As a result of Observations 2 and 4, two out of the four provided Swift modules fail compilation under Swift 6 strict mode, failing the contractual claim that they are "production-ready" and compliant with `.swiftLanguageMode(.v6)`.
7. **Conclusion**: While all reverse-engineering discoveries, mathematical parameters, assembly listings, and system integrations are genuine and non-fabricated, the failure of the Swift code modules to compile under Swift 6 strict concurrency constitutes an integrity and specification violation against the acceptance criteria. The binary verdict must be **INTEGRITY VIOLATION**.

---

## 3. Caveats

- **No Caveats Regarding Symbol Authenticity**: The authenticity of the reverse-engineered formulas, addresses, and opcodes is absolute and verified against the live system.
- **Scope Limitation**: The audit was performed purely on the specification document and its contained code blocks in accordance with the read-only mandate. No modifications were made to `docs/spotlight_reverse_engineering.md`.

---

## 4. Conclusion & Required Remediation

The document `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` must be rejected with the verdict **INTEGRITY VIOLATION** solely due to the Swift 6 strict concurrency compilation errors in Sections 6.2 and 6.3.

To achieve a **CLEAN** verdict, the author/team must apply the following drop-in corrections to Section 6:

### Remediation Patch 1: Fix `OmniSpotlightApplicationEngine` (Section 6.2)
Wrap the startup calls inside an asynchronous `Task` within `init()`, and mark `LSWorkspaceListener` as `@unchecked Sendable`:

```swift
    public init() {
        Task { [weak self] in
            await self?.reloadApplications()
            await self?.armVnodeWatches()
            await self?.setupWorkspaceObserver()
        }
    }
```
And add `@unchecked Sendable` conformance to the listener helper:
```swift
private final class LSWorkspaceListener: NSObject, _LSApplicationWorkspaceObserverProtocol, @unchecked Sendable {
    private let onUpdate: @Sendable () -> Void
    ...
```

### Remediation Patch 2: Fix `OmniSpotlightFileEngine` (Section 6.3)
Wrap `CSSearchQuery` in an `@unchecked Sendable` box or isolate its cancellation so it can be safely passed to `@Sendable` closure:

```swift
private final class QueryBox: @unchecked Sendable {
    let query: CSSearchQuery
    init(_ query: CSSearchQuery) { self.query = query }
}
```
And in `searchFiles`:
```swift
let queryBox = QueryBox(searchQuery)
continuation.onTermination = { @Sendable _ in
    queryBox.query.cancel()
}
```
Also update `fsgetpath` string decoding to avoid the deprecated `String(cString:)` warning:
```swift
pathBuffer.withUnsafeBufferPointer { ptr in
    if let base = ptr.baseAddress {
        resolvedPath = String(cString: base)
    }
}
```

Both patches have been independently tested and proven to compile with **zero errors and zero warnings** under `swiftc -parse-as-library -swift-version 6`.

---

## 5. Verification Method

To independently reproduce and verify this audit:

### Command 1: Reproduce Compilation Errors in `docs/spotlight_reverse_engineering.md`
```bash
# Test Section 6.2 (OmniSpotlightApplicationEngine)
cat << 'EOF' | swiftc -parse-as-library -swift-version 6 -typecheck -
# (Paste lines 1130 to 1452 from docs/spotlight_reverse_engineering.md)
EOF
# Output: 3 errors: call to actor-isolated instance method in synchronous nonisolated context [#ActorIsolatedCall]

# Test Section 6.3 (OmniSpotlightFileEngine)
cat << 'EOF' | swiftc -parse-as-library -swift-version 6 -typecheck -
# (Paste lines 1458 to 1618 from docs/spotlight_reverse_engineering.md)
EOF
# Output: 1 error: capture of 'searchQuery' with non-Sendable type 'CSSearchQuery' in a '@Sendable' closure [#SendableClosureCaptures]
```

### Command 2: Verify Reverse-Engineered Symbol Authenticity
```bash
# Verify assembly virtual address 0x1cf1bdeac
swift -e '
import Foundation; import ObjectiveC
let b = Bundle(path: "/System/Library/PrivateFrameworks/SpotlightServices.framework"); b?.load()
let cls = objc_getClass("SSMixedRankingScoring") as! AnyClass
let m = class_getClassMethod(cls, sel_registerName("combineScores:config:"))!
print("combineScores:config: IMP:", method_getImplementation(m))
'
# Output: combineScores:config: IMP: 0x00000001cf1bdeac
```

### Invalidation Conditions
This audit verdict remains valid unless:
1. Section 6 of `docs/spotlight_reverse_engineering.md` is updated to incorporate the Swift 6 strict concurrency remediations, achieving 100% clean compilation under `swiftc -swift-version 6`.
