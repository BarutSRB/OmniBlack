# Independent Review & Verification Report: Shell Compatibility, Codesigning, and Packaging (M6 R2)

**Agent**: `teamwork_preview_reviewer_m6_r2_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r2_2/`  
**Roles**: Reviewer, Critic  
**Project Root**: `/Users/barut/OmniBlack`  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Date**: 2026-09-18  
**Handoff Type**: Hard  

---

## Review Summary

**Verdict**: **APPROVE**  
**Integrity Assessment**: No integrity violations, dummy stubs, hardcoded test results, or bypasses detected. The implementation in `scripts/build_and_sign.sh` and production binaries conforms strictly to project guidelines.

---

## 1. Observation

### 1.1 Source Inspection of `scripts/build_and_sign.sh`
Inspection of `scripts/build_and_sign.sh` shows the following concrete modifications:
1. **Cross-Shell Directory Resolution (Line 49)**:
   ```bash
   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
   ```
   Safe fallback `:-$0` ensures compatibility when `BASH_SOURCE[0]` is unset or evaluated across subshell wrappers.

2. **Array Initialization & `set -u` Compatibility (Lines 181–190)**:
   ```bash
   BUILD_FLAGS=("-c" "$BUILD_CONFIG")

   if [ ${#BUILD_FLAGS[@]} -gt 0 ]; then
       log_info "Executing: swift build ${BUILD_FLAGS[*]}"
       (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
   else
       log_info "Executing: swift build"
       (cd "$REPO_ROOT" && swift build)
   fi
   ```
   Under macOS stock `/bin/bash` 3.2.57(1)-release, expanding an empty array under `set -u` generates `unbound variable`. Initializing `BUILD_FLAGS` directly with `("-c" "$BUILD_CONFIG")` guarantees the array is never empty, and adding the length check guard `${#BUILD_FLAGS[@]} -gt 0` guarantees safe expansion under strict mode.

3. **Deterministic Product Directory Resolution (Line 194)**:
   ```bash
   BIN_DIR="$(cd "$REPO_ROOT" && swift build -c "$BUILD_CONFIG" --show-bin-path)"
   ```
   Directly queries the SwiftPM binary path corresponding to `$BUILD_CONFIG` without unexpanded array expansion artifacts.

### 1.2 Execution of `/bin/bash ./scripts/build_and_sign.sh --debug`
Executed command:
`/bin/bash ./scripts/build_and_sign.sh --debug`
- Environment: `/bin/bash` version `GNU bash, version 3.2.57(1)-release (arm64-apple-darwin26)`.
- Exit code: `0`.
- Verbatim execution output:
  ```text
  ==> OmniBlack Release Build & Codesign Pipeline
  [INFO] Repository:          /Users/barut/OmniBlack
  [INFO] Build Configuration: debug
  [INFO] Signing Identity:    -
  [INFO] Entitlements:        /Users/barut/OmniBlack/entitlements.plist

  ==> Stage 1: Pre-Flight Verification
  [SUCCESS] Entitlements plist syntax validated.

  ==> Stage 2: Compiling Binaries (debug mode)
  [INFO] Executing: swift build -c debug
  Building for debugging...
  Build complete! (0.49 secs.)
  [SUCCESS] Swift build completed successfully.

  ==> Stage 3: Embedding Entitlements & Codesigning
  [INFO] Codesigning: omniblackd -> /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd
  [SUCCESS] Signed 'omniblackd' successfully.
  [INFO] Codesigning: omniblack-watchdog -> /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog
  [SUCCESS] Signed 'omniblack-watchdog' successfully.

  ==> Stage 4: Cryptographic & Entitlement Verification
  [INFO] Verifying signature on: /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd
  [SUCCESS] Signature validity verified for: omniblackd
  [SUCCESS] Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in omniblackd.
  [INFO] Verifying signature on: /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog
  [SUCCESS] Signature validity verified for: omniblack-watchdog
  [SUCCESS] Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in omniblack-watchdog.

  ==> Stage 5: Executable Sanity Check
  [INFO] Running: /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd --version
  omniblackd 0.1.0 — Standalone macOS Tiling Window Manager & Desktop Shell
  [INFO] Running: /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog --version
  omniblack-watchdog 0.1.0 — Resilient Fail-Safe Supervisor for OmniBlack

  [SUCCESS] Build & codesign complete! Binaries ready for deployment:
  [INFO]   - /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd
  [INFO]   - /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog
  ```
All 5 stages completed with `[SUCCESS]`.

### 1.3 Execution of `/bin/bash ./scripts/build_and_sign.sh --release`
Executed command:
`/bin/bash ./scripts/build_and_sign.sh --release`
- Environment: `/bin/bash` version `3.2.57(1)-release`.
- Exit code: `0`.
- Verbatim execution output:
  ```text
  ==> OmniBlack Release Build & Codesign Pipeline
  [INFO] Repository:          /Users/barut/OmniBlack
  [INFO] Build Configuration: release
  [INFO] Signing Identity:    -
  [INFO] Entitlements:        /Users/barut/OmniBlack/entitlements.plist

  ==> Stage 1: Pre-Flight Verification
  [SUCCESS] Entitlements plist syntax validated.

  ==> Stage 2: Compiling Binaries (release mode)
  [INFO] Executing: swift build -c release
  Building for production...
  Build complete! (6.84 secs.)
  [SUCCESS] Swift build completed successfully.

  ==> Stage 3: Embedding Entitlements & Codesigning
  [INFO] Codesigning: omniblackd -> /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd
  [SUCCESS] Signed 'omniblackd' successfully.
  [INFO] Codesigning: omniblack-watchdog -> /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog
  [SUCCESS] Signed 'omniblack-watchdog' successfully.

  ==> Stage 4: Cryptographic & Entitlement Verification
  [INFO] Verifying signature on: /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd
  [SUCCESS] Signature validity verified for: omniblackd
  [SUCCESS] Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in omniblackd.
  [INFO] Verifying signature on: /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog
  [SUCCESS] Signature validity verified for: omniblack-watchdog
  [SUCCESS] Entitlement 'com.apple.private.skylight.universal-owner' confirmed embedded in omniblack-watchdog.

  ==> Stage 5: Executable Sanity Check
  [INFO] Running: /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd --version
  omniblackd 0.1.0 — Standalone macOS Tiling Window Manager & Desktop Shell
  [INFO] Running: /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog --version
  omniblack-watchdog 0.1.0 — Resilient Fail-Safe Supervisor for OmniBlack

  [SUCCESS] Build & codesign complete! Binaries ready for deployment:
  [INFO]   - /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd
  [INFO]   - /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog
  ```
All 5 stages completed with `[SUCCESS]`.

### 1.4 Independent Codesign & Entitlement Verification
Executed independent verification commands using `/usr/bin/codesign`:
1. **Debug Binaries**:
   - `omniblackd`:
     ```text
     /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd: valid on disk
     /Users/barut/OmniBlack/.build/out/Products/Debug/omniblackd: satisfies its Designated Requirement
     ```
     Entitlements embedded:
     - `com.apple.private.SkyLight.displaycontrol` -> `<true/>`
     - `com.apple.private.SkyLight.screencapturedirect` -> `<true/>`
     - `com.apple.private.SkyLight.systemgestures` -> `<true/>`
     - `com.apple.private.skylight.universal-owner` -> `<true/>`
   - `omniblack-watchdog`:
     ```text
     /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog: valid on disk
     /Users/barut/OmniBlack/.build/out/Products/Debug/omniblack-watchdog: satisfies its Designated Requirement
     ```
     Entitlements embedded: All 4 entitlements identical to above.

2. **Release Binaries**:
   - `omniblackd`:
     ```text
     /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd: valid on disk
     /Users/barut/OmniBlack/.build/out/Products/Release/omniblackd: satisfies its Designated Requirement
     ```
     Entitlements embedded: All 4 entitlements identical to above.
   - `omniblack-watchdog`:
     ```text
     /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog: valid on disk
     /Users/barut/OmniBlack/.build/out/Products/Release/omniblack-watchdog: satisfies its Designated Requirement
     ```
     Entitlements embedded: All 4 entitlements identical to above.

### 1.5 Test Suite Status
Executed `swift test`:
- 245/245 tests passed across 19 suites in 1.262 seconds.
- 0 failures, 0 errors, 0 warnings.

---

## 2. Logic Chain

1. **Root Cause Analysis (Observation 1.1)**:
   In Bash 3.2, attempting to expand an empty array via `${arr[*]}` or `"${arr[@]}"` when `set -u` is active treats the variable as unset, throwing `BUILD_FLAGS[*]: unbound variable`.
2. **Evaluation of Fix (Observation 1.1, 1.2, 1.3)**:
   By initializing `BUILD_FLAGS=("-c" "$BUILD_CONFIG")`, the array is guaranteed to contain at least two elements under both debug and release configurations. The accompanying length check `[ ${#BUILD_FLAGS[@]} -gt 0 ]` provides defense-in-depth against empty expansions.
3. **Execution Grounding (Observation 1.2, 1.3)**:
   Both configurations (`--debug` and `--release`) were directly invoked with `/bin/bash` (version 3.2.57). In both invocations, stages 1 through 5 succeeded without interruption or warnings.
4. **Independent Signature & Entitlements Audit (Observation 1.4)**:
   Running `/usr/bin/codesign --verify --deep --strict -vvv` proved that the binary signatures are cryptographically valid and satisfy designated requirements. Inspecting the embedded XML payload confirmed the presence of all 4 critical SkyLight private entitlements (`com.apple.private.skylight.universal-owner`, `com.apple.private.SkyLight.systemgestures`, `com.apple.private.SkyLight.screencapturedirect`, `com.apple.private.SkyLight.displaycontrol`).
5. **Executable Sanity & Regression Check (Observation 1.2, 1.3, 1.5)**:
   Invoking the signed binaries directly with `--version` proved that the binaries execute properly without link-time or code-signing load errors. The entire test suite of 245 tests passes without regressions.

---

## 3. Caveats

1. **Concurrent SwiftPM Builds**:
   If another `swift test` or `swift build` is executed in parallel, SwiftPM acquires an exclusive file lock on `.build/`, which causes subsequent SwiftPM commands to wait until the lock is released. For deployment packaging isolated from concurrent builds, the script provides `--output-dir <DIR>`, which was tested and verified to work correctly.
2. **Private Entitlements AMFI Enforcement**:
   The embedded entitlement `com.apple.private.skylight.universal-owner` is an Apple-internal restricted entitlement. In a development environment without Apple internal provisioning certificates, binaries signed ad-hoc (`-`) require SIP/AMFI configuration or development mode to bind `com.apple.dock.server`, which is standard for OmniBlack's architecture.

---

## 4. Conclusion

The remediation delivered by worker M6 R2 is complete, robust, and verified:
- `scripts/build_and_sign.sh` is 100% compatible with macOS stock `/bin/bash` 3.2 under `set -euo pipefail`.
- Both `/bin/bash ./scripts/build_and_sign.sh --debug` and `/bin/bash ./scripts/build_and_sign.sh --release` execute with exit code 0 and pass all 5 stages.
- Codesigning is valid and private SkyLight universal-owner entitlements are properly embedded in all binaries.
- The verdict is **APPROVE**.

---

## 5. Verification Method

To independently verify these findings:

1. **Verify Stock Bash 3.2 Debug Build & Sign**:
   ```bash
   /bin/bash ./scripts/build_and_sign.sh --debug
   ```
   *Expected*: Exits 0; all 5 stages display `[SUCCESS]`.

2. **Verify Stock Bash 3.2 Release Build & Sign**:
   ```bash
   /bin/bash ./scripts/build_and_sign.sh --release
   ```
   *Expected*: Exits 0; all 5 stages display `[SUCCESS]`.

3. **Verify Cryptographic Signatures**:
   ```bash
   /usr/bin/codesign --verify --deep --strict -vvv .build/out/Products/Release/omniblackd
   /usr/bin/codesign --verify --deep --strict -vvv .build/out/Products/Release/omniblack-watchdog
   ```
   *Expected*: `valid on disk` and `satisfies its Designated Requirement`.

4. **Verify Embedded Entitlements**:
   ```bash
   /usr/bin/codesign -d --entitlements :- .build/out/Products/Release/omniblackd 2>/dev/null | grep universal-owner
   ```
   *Expected*: `<key>com.apple.private.skylight.universal-owner</key>`.

5. **Verify Full Test Suite**:
   ```bash
   swift test
   ```
   *Expected*: Exits 0; 245/245 tests pass.

---

## 6. Adversarial Stress-Test Matrix

| Challenge / Attack Angle | Test Procedure | Result | Status |
|---|---|---|---|
| **Empty Array Expansion** | Tested `set -u` in bash 3.2 with `BUILD_FLAGS=("-c" "$BUILD_CONFIG")` | No unbound variable error | **PASS** |
| **Alternative Shell (zsh)** | `/bin/zsh ./scripts/build_and_sign.sh --skip-build --release` | Completed stages 1, 3, 4, 5 with exit code 0 | **PASS** |
| **Output Directory Packaging** | `/bin/bash ./scripts/build_and_sign.sh --skip-build --release --output-dir dist/release` | Binaries copied, signed in `dist/`, verified | **PASS** |
| **Invalid CLI Arguments** | `/bin/bash ./scripts/build_and_sign.sh --invalid-flag` | Caught unknown option, printed help, exited 1 | **PASS** |
| **Binary Executability** | `.build/out/Products/Release/omniblackd --version` | Clean execution, no dynamic linker or codesign faults | **PASS** |
| **Strict Signature Checks** | `/usr/bin/codesign --verify --deep --strict` on all 4 binaries | All 4 binaries pass verification | **PASS** |
