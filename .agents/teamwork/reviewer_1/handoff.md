# Technical & SPI Accuracy Review Report

**Reviewer**: Reviewer 1 (Technical & SPI Accuracy Reviewer & Adversarial Critic)  
**Date**: 2026-09-24  
**Target Document**: `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`  
**Host Target Platform**: macOS 27.2 (Darwin 27.2.0 arm64, Apple Silicon, Build 26B5091g)  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

Direct, independent empirical observations were collected across the macOS 27.2 host environment using dynamic Objective-C introspection, Darwin kernel syscalls, Mach MIG symbol inspection, binary protobuf decoding, and the Swift 6 compiler (`swiftc -swift-version 6 -strict-concurrency=complete`).

### O1. Host Operating System Environment
- **Command**: `sw_vers && uname -a`
- **Verbatim Output**:
  ```text
  ProductName:		macOS
  ProductVersion:		27.2
  BuildVersion:		26B5091g
  Darwin BarutsMacStudio 27.2.0 Darwin Kernel Version 27.2.0: Sun Sep 13 19:46:18 PDT 2026; root:xnu-13432.40.162~92/RELEASE_ARM64_T6041 arm64
  ```

### O2. Verification of Section 7.1 Independent CLI Scripts
All five independent verification scripts documented in Section 7.1 of `docs/spotlight_reverse_engineering.md` were executed verbatim:
1. **Script 1 (SSMixedRankingConfig constants)**:
   - Output matched verbatim: `DisplayName Weight: 9`, `Engagement Decay Rate: 4.407987e-08`, `Freshness Decay Rate: 2.674179e-07`, `Freshness Pivot Point: 120`.
2. **Script 2 (_LSLocalizedStringRecord multi-locale extraction)**:
   - Output matched verbatim: `Cached Locales Count: 43 | French: Calculatrice | Turkish: Hesap Makinesi`.
3. **Script 3 (Biome App.InFocus SEGB segment inspection)**:
   - Output matched verbatim: 14 active segment files found in `~/Library/Biome/streams/restricted/App.InFocus/local/`, exactly `524288` bytes each, with magic header `b'SEGB'` and valid protobuf payloads.
4. **Script 4 (Kernel vnode bitmask 0x27 in SPAppManager)**:
   - Output matched verbatim: `SPAppManager IMP: 0x21b25e76c | Instruction 0x528004e2: Rd = w2, imm = 0x27 (39)`. Instruction decoded to `mov w2, #0x27` (`NOTE_DELETE (0x01) | NOTE_WRITE (0x02) | NOTE_EXTEND (0x04) | NOTE_RENAME (0x20)`).
5. **Script 5 (Darwin kernel fsgetpath inode resolution)**:
   - Output matched verbatim: Inode `274676351` on volume `/Users/barut/OmniBlack` resolved via `fsgetpath` to `/Users/barut/OmniBlack/Package.swift` in 37 bytes.

### O3. Mach MIG Interface in `mds_stores` Binary
- **Command**: `strings /System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds_stores | grep -E "idoStoreAttributes|idoSetStore"`
- **Verbatim Output**:
  ```text
  idoStoreAttributesFromImporter
  kern_return_t idoStoreAttributesFromImporter(mach_port_t, uint64_t, mds_task_id_t, int32_t, mds_internal_token_id_t, uid_t, gid_t, uint32_t, uint32_t, plist_bytes_t, mach_msg_type_number_t, plist_bytes_t, mach_msg_type_number_t, int, int, uint64_t, plist_bytes_t, mach_msg_type_number_t, plist_bytes_t, mach_msg_type_number_t, oid_vector_t, mach_msg_type_number_t, oid_vector_t, mach_msg_type_number_t)
  idoSetStoreProperty
  kern_return_t idoSetStoreProperty(mach_port_t, plist_bytes_t, mach_msg_type_number_t)
  ```
  The parameter list in `docs/spotlight_reverse_engineering.md:431-463` is a 100% exact match.

### O4. CoreSpotlight `CSFilesSearchQueryContext` Flags and XPC Dictionary
- Dynamic introspection of `[CSFilesSearchQueryContext xpc_dictionary]` revealed:
  - Initial `flags`: `0x200000` (`setIncludeMDResults: true`).
  - After `setFsOnly: true`: `flags = 0x200080` (adds `0x80`).
  - Serialized XPC dictionary keys match Table 3.4.B: `"f"`, `"qi"`, `"qos"`, `"batsz"`, `"dsl1"`, `"ct"`, `"drc"`, `"mxc"`, `"frex"`, `"fha"`, `"exp"`, `"uqo"`.

### O5. Swift 6 Strict Concurrency Compiler Failures in Section 6
Compiling the Section 6 Swift 6 blueprints using `swiftc -c -swift-version 6 -strict-concurrency=complete` produced three fatal errors:
1. **`OmniSpotlightApplicationEngine.init()` (`docs/spotlight_reverse_engineering.md:1291-1295`)**:
   ```text
   <stdin>:162:9: error: call to actor-isolated instance method 'reloadApplications()' in a synchronous nonisolated context [#ActorIsolatedCall]
   <stdin>:163:9: error: call to actor-isolated instance method 'armVnodeWatches()' in a synchronous nonisolated context [#ActorIsolatedCall]
   <stdin>:164:9: error: call to actor-isolated instance method 'setupWorkspaceObserver()' in a synchronous nonisolated context [#ActorIsolatedCall]
   ```
2. **`OmniSpotlightFileEngine.searchFiles()` (`docs/spotlight_reverse_engineering.md:1613-1615`)**:
   ```text
   <stdin>:136:17: error: capture of 'searchQuery' with non-Sendable type 'CSSearchQuery' in a '@Sendable' closure [#SendableClosureCaptures]
   ```

### O6. Multi-Volume Inode Resolution Discard in Section 6.3
In `docs/spotlight_reverse_engineering.md:1555-1581`:
```swift
let parts = item.uniqueIdentifier.split(separator: "-")
guard parts.count == 2, let oid = UInt64(parts[0]) else { continue }

// Resolve absolute path via Darwin kernel fsgetpath
var resolvedPath = item.attributeSet.path ?? ""
if resolvedPath.isEmpty, var fsid = defaultFsid { // BUG: Discards parts[1]!
    var pathBuffer = [CChar](repeating: 0, count: 1024)
    if fsgetpath(&pathBuffer, pathBuffer.count, &fsid, oid) > 0 {
        resolvedPath = String(cString: pathBuffer)
    }
}
```
`parts[1]` contains the exact filesystem ID of the volume enclosing the inode, but the code ignores `parts[1]` and passes `defaultFsid = volumeFsids.values.first`.

### O7. SPI Method Signature Inaccuracies in Section 5.1
1. **`+[SSMixedRankingScoring _getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:]`**:
   - `docs/spotlight_reverse_engineering.md:1003-1006` lists 4 parameters:
     ```objc
     + (float)_getTimeDecayedEngagementsScore:(NSArray<NSString *> *)launchStrings 
                                  launchDates:(NSArray<NSDate *> *)launchDates 
                                withEvaluator:(id)evaluator 
                                       config:(SSMixedRankingConfig *)config;
     ```
   - Inspection of runtime type encoding: `f56@0:8@16@24@32@40@48` (7 registers: self, _cmd, and 5 arguments).
   - Live assembly at caller `+[SSMixedRankingScoring _scoreResultEngagement:withEvaluator:config:]` (`0x1cf1bf86c`–`0x1cf1bf884`):
     - `x2 = item` (`PRSRankingItem *`)
     - `x3 = launchStrings`
     - `x4 = launchDates`
     - `x5 = evaluator`
     - `x6 = config`
     The 1st parameter `(PRSRankingItem *)item` was omitted from the header.
2. **`+[SSMixedRankingScoring _availability:weightSumPresent:config:]`**:
   - `docs/spotlight_reverse_engineering.md:996-998` lists selector as `_availability:weightSumTotal:config:`.
   - Runtime method signature encoding: `f32@0:8f16f20@24`, selector is `_availability:weightSumPresent:config:`.

### O8. Table 4.3.C Reference Lengths & Penalty Strengths vs. Runtime Defaults
Inspection of default property dictionaries on `SSMixedRankingConfig`:
- `kMDItemPath`: Runtime is $L_{\text{ref}} = 8, P = 0.20$. Table lists $L_{\text{ref}} = 60, P = 0.30$.
- `kMDItemFSName`: Runtime is $L_{\text{ref}} = 100, P = 0.40$. Table lists $L_{\text{ref}} = 30, P = 0.35$.
- `_kMDItemSnippet`: Runtime key is `_kMDItemSnippet`, $L_{\text{ref}} = 80, P = 0.80$. Table lists `kMDItemTextContentSnippet`, $L_{\text{ref}} = 120, P = 0.50$.
- `kMDItemAuthors`: Runtime is $L_{\text{ref}} = 20, P = 0.20$. Table lists $L_{\text{ref}} = 40, P = 0.30$.
- `kMDItemDescription`: Runtime is $L_{\text{ref}} = 20, P = 0.35$. Table lists $L_{\text{ref}} = 100, P = 0.50$.

---

## 2. Logic Chain

1. **Premise 1 (Anti-Cheating & Integrity)**:
   - Observation O1, O2, O3, O4 confirm that the document represents authentic reverse-engineered artifacts. No hardcoded test results, facade stubs, fabricated logs, or unauthorized shortcuts exist.
   - Therefore, the work satisfies the integrity baseline.

2. **Premise 2 (Swift 6 Strict Concurrency Mandate)**:
   - OmniBlack guidelines (`AGENTS.md`) mandate: *"All Swift code must comply with Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`) with zero warnings and zero errors."*
   - Observation O5 directly demonstrates that `OmniSpotlightApplicationEngine` and `OmniSpotlightFileEngine` fail compilation under Swift 6 with 4 errors (`#ActorIsolatedCall`, `#SendableClosureCaptures`).
   - Therefore, the Swift 6 blueprint in Section 6 cannot be approved without remediation.

3. **Premise 3 (Filesystem Architecture Correctness)**:
   - In macOS APFS, each volume possesses a unique filesystem identifier (`fsid_t`).
   - Spotlight queries index all mounted volumes (System SSV, Data volume, Preboot cryptex, external disks).
   - In Observation O6, `OmniSpotlightFileEngine` discards `parts[1]` (the item's volume `fsid`) and passes `defaultFsid`. For any item on a secondary volume, `fsgetpath` will receive an invalid or mismatched `fsid`, causing path lookup failures.
   - Therefore, the file engine contains a logic bug that breaks multi-volume search.

4. **Premise 4 (SPI Accuracy Standards)**:
   - Observation O7 proves that `SSMixedRankingScoring._getTimeDecayedEngagementsScore:...` takes 5 Objective-C parameters (`item`, `launchStrings`, `launchDates`, `evaluator`, `config`), whereas Section 5.1 specifies only 4 parameters.
   - Using this header signature in Objective-C/Swift bridging would corrupt register allocation (`x2`–`x6`) and trigger memory faults.

5. **Conclusion**:
   - Because the findings include compiler-breaking strict concurrency failures and runtime path resolution bugs, the review verdict must be **REQUEST_CHANGES**.

---

## 3. Caveats

1. **System Version Specificity**:
   - Disassembly addresses (e.g. `0x1cf1c3f00`, `0x21b25e76c`) were verified on macOS 27.2 (Build 26B5091g). Future point releases may shift virtual addresses within the dyld shared cache.
2. **Private Entitlements**:
   - `CoreDuet` (`com.apple.coreduetd.knowledge`) requires a restricted global-name Mach lookup exception. The decision to bypass `CoreDuet` in favor of reading the user-space Biome `SEGB` ring buffer was verified as functionally non-blocking and zero-entitlement on this host.

---

## 4. Conclusion

The specification `docs/spotlight_reverse_engineering.md` provides an extraordinary, rigorous, and authentic reverse-engineering of macOS Spotlight's internal search architecture. The assembly extractions, mathematical decay formulations, kernel vnode hooks, Mach MIG signatures, and Biome stream formats are verified accurate on macOS 27.2.

However, changes are required before final approval:
1. Fix the 4 Swift 6 strict concurrency compilation errors in Section 6.2 and 6.3.
2. Fix multi-volume `fsid` resolution in `OmniSpotlightFileEngine` by parsing `parts[1]`.
3. Correct the decompiled method signature for `_getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:` in Section 5.1 to include `(PRSRankingItem *)item`.
4. Correct the selector keyword `_availability:weightSumPresent:config:` in Section 5.1.
5. Reconcile Table 4.3.C reference lengths and penalty strengths with default runtime configuration.

---

## 5. Verification Method

To independently verify all findings and validate fixes:

1. **Verify Swift 6 Strict Concurrency Compilation**:
   ```bash
   swiftc -c -swift-version 6 -strict-concurrency=complete -o /dev/null <(sed -n '1129,1453p' docs/spotlight_reverse_engineering.md)
   swiftc -c -swift-version 6 -strict-concurrency=complete -o /dev/null <(sed -n '1457,1619p' docs/spotlight_reverse_engineering.md)
   swiftc -c -swift-version 6 -strict-concurrency=complete -o /dev/null <(sed -n '1623,1783p' docs/spotlight_reverse_engineering.md)
   ```
2. **Verify `_getTimeDecayedEngagementsScore:` Argument Count**:
   ```bash
   swift -e '
   import ObjectiveC; import Foundation
   Bundle(path: "/System/Library/PrivateFrameworks/SpotlightServices.framework")?.load()
   let cls = objc_getClass("SSMixedRankingScoring") as! AnyClass
   let m = class_getClassMethod(cls, NSSelectorFromString("_getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:"))!
   assert(method_getNumberOfArguments(m) == 7, "Must have 7 arguments (self, cmd, + 5 params)")
   '
   ```
3. **Verify Multi-Volume Inode Resolution**:
   Run `fsgetpath` on inodes across both `/System/Volumes/Data` and root snapshot to verify `fsid` routing.

---

## Detailed Quality Review

### Review Summary
- **Verdict**: **REQUEST_CHANGES**
- **Adherence to OmniBlack API Hierarchy**: **EXCELLENT** (Restricted/Private APIs strictly prioritized over public Cocoa/AX APIs).
- **Technical Rigor & Grounding**: **OUTSTANDING** (Verified against live Darwin kernel, dyld shared cache, and daemons).

### Findings

#### [Critical] Finding 1: Swift 6 Strict Concurrency Compile Failures in Section 6
- **What**: `OmniSpotlightApplicationEngine.init()` synchronously calls actor-isolated methods (`reloadApplications()`, `armVnodeWatches()`, `setupWorkspaceObserver()`), and `OmniSpotlightFileEngine.searchFiles()` captures non-Sendable `CSSearchQuery` in an `@Sendable` closure.
- **Where**: `docs/spotlight_reverse_engineering.md`, lines 1291–1295 and 1613–1615.
- **Why**: Under `-swift-version 6 -strict-concurrency=complete`, this triggers 4 fatal compiler errors, violating the OmniBlack strict concurrency mandate.
- **Suggested Fix**:
  - Convert `OmniSpotlightApplicationEngine` initialization to an async factory (`public static func create() async -> OmniSpotlightApplicationEngine`) or decouple the initial synchronous load.
  - Wrap `CSSearchQuery` in an `@unchecked Sendable` box or use `@preconcurrency import CoreSpotlight`.

#### [Major] Finding 2: Multi-Volume Inode Resolution Discards `fsid`
- **What**: `OmniSpotlightFileEngine` splits the result identifier `<OID>-<fsid>`, extracts the OID, but discards `parts[1]` and defaults to the first scope's `fsid`.
- **Where**: `docs/spotlight_reverse_engineering.md`, lines 1571–1581.
- **Why**: Multi-volume search hits (e.g. Cryptex, external storage, secondary partitions) will fail or return corrupt paths because `fsgetpath` is executed against the wrong filesystem.
- **Suggested Fix**:
  ```swift
  let parts = item.uniqueIdentifier.split(separator: "-")
  guard parts.count == 2, let oid = UInt64(parts[0]), let fsidVal = Int32(parts[1]) else { continue }
  var fsid = fsid_t(val: (fsidVal, 0))
  var pathBuffer = [CChar](repeating: 0, count: 1024)
  if fsgetpath(&pathBuffer, pathBuffer.count, &fsid, oid) > 0 {
      resolvedPath = String(cString: pathBuffer)
  }
  ```

#### [Major] Finding 3: Missing Argument in `SSMixedRankingScoring` Decompiled Header
- **What**: `+[SSMixedRankingScoring _getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:]` is missing its first parameter `(PRSRankingItem *)item`.
- **Where**: `docs/spotlight_reverse_engineering.md`, lines 1003–1006.
- **Why**: The method actually accepts 5 arguments. Any direct dynamic invocation or bridging header based on the documented 4-argument signature will corrupt register state and crash.
- **Suggested Fix**:
  ```objc
  + (float)_getTimeDecayedEngagementsScore:(PRSRankingItem *)item 
                             launchStrings:(NSArray<NSString *> *)launchStrings 
                               launchDates:(NSArray<NSDate *> *)launchDates 
                             withEvaluator:(id)evaluator 
                                    config:(SSMixedRankingConfig *)config;
  ```

#### [Minor] Finding 4: Table 4.3.C Parameter Discrepancy with Default Runtime
- **What**: Reference lengths and penalty strengths in Table 4.3.C differ from `SSMixedRankingConfig` runtime defaults (e.g. `kMDItemPath`, `_kMDItemSnippet`, `kMDItemFSName`).
- **Where**: `docs/spotlight_reverse_engineering.md`, lines 766–778.
- **Why**: May lead developers to implement outdated or non-standard ranking bounds.
- **Suggested Fix**: Clarify whether Table 4.3.C is a custom heuristic profile or update values to match the live runtime dictionaries.

---

## Detailed Adversarial Review

### Challenge Summary
- **Overall Risk Assessment**: **MEDIUM**
- The core architecture is solid, but edge cases in binary parsing, concurrency isolation, and multi-volume handling create stability and correctness risks.

### Challenges

#### [High] Challenge 1: Biome Protobuf Heuristic Scanning & Hardcoded 2031 Epoch Cap
- **Assumption Challenged**: Sliding window scanning for byte `0x32` and `0x21` reliably identifies `BMAppInFocus` protobuf records.
- **Attack Scenario**: Binary strings containing ASCII `'2'` (`0x32`) or floating point values with mantissa bytes matching `0x21` can produce false positives. Moreover, line 1242 hardcodes `ts < 950_000_000` (Apple reference date seconds, corresponding to March 2031).
- **Blast Radius**: In 2031, all application frecency scores will instantly drop to zero.
- **Mitigation**: Remove the static upper bound `950_000_000` in favor of dynamic `currentTime.timeIntervalSinceReferenceDate` and validate field lengths against total segment bounds.

#### [Medium] Challenge 2: Kernel Vnode File Descriptor Leakage
- **Assumption Challenged**: `open(path, O_EVTONLY)` in `armVnodeWatches()` is safe across engine lifecycles.
- **Attack Scenario**: If `armVnodeWatches()` is invoked multiple times without disposing prior `vnodeSources`, open file descriptors will leak, exhausting process FD limits.
- **Blast Radius**: File descriptor exhaustion leading to application failure.
- **Mitigation**: Cancel and clear existing `vnodeSources` before allocating new dispatch sources.

---

## Integrity Violation Audit Checklist

| Check | Status | Verification Evidence |
|---|---|---|
| Hardcoded test results / expected outputs | **PASSED** | Math engines implement real formulas (`logf`, `exp`, `powf`). |
| Dummy or facade implementations | **PASSED** | Real reflection and syscall implementations; zero stubs. |
| Shortcuts bypassing core task | **PASSED** | Full coverage of Applications, Files, Daemons, and IPC. |
| Fabricated verification outputs | **PASSED** | All 5 CLI scripts executed live on host with 100% matched output. |
| Self-certifying work without genuine verification | **PASSED** | Verified directly against Darwin 27.2.0 kernel and system frameworks. |

**Integrity Finding**: **NO INTEGRITY VIOLATION DETECTED**. The work is genuine, thorough, and technically authentic.

---

## Final Verdict & Actionable Remediation Plan

**Verdict**: **REQUEST_CHANGES**

### Required Action Items for Worker 1:
1. **Remediate Swift 6 Concurrency in Section 6.2**:
   - Update `OmniSpotlightApplicationEngine` to avoid calling actor-isolated methods in synchronous `init()`. Provide an asynchronous factory method `public static func create() async -> OmniSpotlightApplicationEngine`.
2. **Remediate Swift 6 Concurrency in Section 6.3**:
   - Resolve the capture of non-Sendable `CSSearchQuery` in `continuation.onTermination` using an isolated wrapper or `@unchecked Sendable` box.
3. **Fix Multi-Volume `fsid` Inode Resolution in Section 6.3**:
   - Extract `parts[1]` from `item.uniqueIdentifier` as `Int32` and construct `fsid_t(val: (fsidVal, 0))` to pass into `fsgetpath`.
4. **Fix Decompiled SPI Signatures in Section 5.1**:
   - Add `(PRSRankingItem *)item` to `_getTimeDecayedEngagementsScore:launchStrings:launchDates:withEvaluator:config:`.
   - Update selector keyword `_availability:weightSumPresent:config:`.
