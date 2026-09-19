# Handoff Report: Stock macOS `/bin/bash` Compatibility for `scripts/build_and_sign.sh`

**Agent**: `teamwork_preview_explorer_m6_r2_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/`  
**Role**: Shell Script Stock Bash Compatibility Specialist, Explorer  
**Date**: 2026-09-18  
**Handoff Type**: Hard (Investigation & Solution Formulation Complete)

---

## 1. Observation

### 1.1 Verbatim Failure Under macOS Stock `/bin/bash`
- **Command**: `/bin/bash ./scripts/build_and_sign.sh --debug`
- **Exit Code**: `1`
- **Verbatim Output**:
  ```
  ==> OmniBlack Release Build & Codesign Pipeline
  [INFO] Repository:          /Users/barut/OmniBlack
  [INFO] Build Configuration: debug
  [INFO] Signing Identity:    -
  [INFO] Entitlements:        /Users/barut/OmniBlack/entitlements.plist

  ==> Stage 1: Pre-Flight Verification
  [SUCCESS] Entitlements plist syntax validated.

  ==> Stage 2: Compiling Binaries (debug mode)
  ./scripts/build_and_sign.sh: line 186: BUILD_FLAGS[*]: unbound variable
  ```

### 1.2 Exact Target File Lines (`scripts/build_and_sign.sh:180-189`)
Prior to remediation:
```bash
180: if [ "$SKIP_BUILD" -eq 0 ]; then
181:     log_step "Stage 2: Compiling Binaries ($BUILD_CONFIG mode)"
182:     BUILD_FLAGS=()
183:     if [ "$BUILD_CONFIG" = "release" ]; then
184:         BUILD_FLAGS+=("-c" "release")
185:     fi
186: 
187:     log_info "Executing: swift build ${BUILD_FLAGS[*]}"
188:     (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
189:     log_success "Swift build completed successfully."
190: fi
```

### 1.3 Minimal Bash 3.2 Array Expansion Behavior Under `set -u`
- **Command**: `/bin/bash -c 'set -eu; a=(); echo "${a[*]}"'`  
  *Result*: `exit 1`, `/bin/bash: a[*]: unbound variable`
- **Command**: `/bin/bash -c 'set -eu; a=(); echo "${a[@]}"'`  
  *Result*: `exit 1`, `/bin/bash: a[@]: unbound variable`
- **Command**: `/bin/bash -c 'set -eu; a=(); echo "len: ${#a[@]}"'`  
  *Result*: `exit 0`, `len: 0` (Safe check)
- **Command**: `/bin/bash -c 'set -eu; a=(); echo "flags: ${a[*]:-}"'`  
  *Result*: `exit 0`, `flags: ` (Safe string conversion)
- **Command**: `/bin/bash -c 'set -eu; a=(); set -- "${a[@]:-}"; echo "$#"'`  
  *Result*: `exit 0`, `1` (Unsafe argument expansion: produces empty string `""` positional argument)

### 1.4 SCRIPT_DIR Shell Fallback (`scripts/build_and_sign.sh:49`)
- **Prior State**: `SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"`
- **Invocation under `/bin/zsh ./scripts/build_and_sign.sh --debug`**:  
  `./scripts/build_and_sign.sh:49: BASH_SOURCE[0]: parameter not set`
- **Fixed State**: `SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"`  
  Succeeds identically across bash 3.2, bash 5, and zsh.

### 1.5 Verification Invocations Following Remediation
1. `/bin/bash ./scripts/build_and_sign.sh --debug` -> Exit `0`. All 5 stages succeeded. Signed binaries in `.build/out/Products/Debug`.
2. `/bin/bash ./scripts/build_and_sign.sh --release` -> Exit `0`. All 5 stages succeeded. Signed binaries in `.build/out/Products/Release`.
3. `./scripts/build_and_sign.sh --debug` (Homebrew bash 5.3) -> Exit `0`. All 5 stages succeeded.
4. `./scripts/build_and_sign.sh --release` (Homebrew bash 5.3) -> Exit `0`. All 5 stages succeeded.
5. `/bin/zsh ./scripts/build_and_sign.sh --debug` -> Exit `0`. All 5 stages succeeded.
6. `/bin/zsh ./scripts/build_and_sign.sh --release` -> Exit `0`. All 5 stages succeeded.
7. `swift test` -> Exit `0`. 245 of 245 tests in 19 suites passed after 1.240 seconds.

---

## 2. Logic Chain

1. **Step 1 (Root Cause Identification)**:
   - *Observation*: Reviewer 2 reported and reproduced `BUILD_FLAGS[*]: unbound variable` at line 186 when executing `/bin/bash ./scripts/build_and_sign.sh --debug`.
   - *Reasoning*: In GNU Bash 3.2 (macOS default `/bin/bash`), an empty array variable with `set -u` is treated as unset. Because lines 182-185 only appended to `BUILD_FLAGS` when `BUILD_CONFIG == "release"`, `BUILD_FLAGS` remained an empty array `()` during debug builds.
   - *Deduction*: Any expansion of `${BUILD_FLAGS[*]}` or `"${BUILD_FLAGS[@]}"` under `set -u` in bash 3.2 causes immediate script abort with code 1.

2. **Step 2 (Flawed Workaround Avoidance)**:
   - *Observation*: Using `"${BUILD_FLAGS[@]:-}"` was previously attempted on line 192, causing `swift build` to receive an empty string `""` argument (`error: Unexpected argument ''`).
   - *Reasoning*: Parameter expansion `:-` on an array evaluates to an empty string scalar in bash 3.2, creating an unwanted empty positional parameter rather than expanding to zero arguments.
   - *Deduction*: We must avoid `"${BUILD_FLAGS[@]:-}"` as an argument array.

3. **Step 3 (Dual-Mechanism Solution Design)**:
   - *Observation*: Line 192 unconditionally uses `swift build -c "$BUILD_CONFIG" --show-bin-path`. In Swift Package Manager, `swift build -c debug` and `swift build -c release` are both valid build configuration arguments.
   - *Reasoning*: Unconditionally setting `BUILD_FLAGS=("-c" "$BUILD_CONFIG")` ensures `BUILD_FLAGS` is always non-empty and mirrors line 192's behavior.
   - *Reasoning*: Adding a structural guard `if [ ${#BUILD_FLAGS[@]} -gt 0 ]; then ... else ... fi` leverages `${#a[@]}` (which safely returns `0` in bash 3.2 under `set -u`), guaranteeing that even if `BUILD_FLAGS` were ever empty, array expansion is never evaluated.
   - *Deduction*: This completely eliminates the unbound variable crash for `--debug` while maintaining clean argument passing.

4. **Step 4 (Secondary Shell Resilience)**:
   - *Observation*: Invoking `./scripts/build_and_sign.sh` under `/bin/zsh` triggered `BASH_SOURCE[0]: parameter not set` at line 49 under `set -u`.
   - *Reasoning*: Parameter default `${BASH_SOURCE[0]:-$0}` evaluates to `$0` when `BASH_SOURCE` is unset in zsh, while evaluating to `${BASH_SOURCE[0]}` in bash.
   - *Deduction*: Updating line 49 provides full cross-shell portability across bash 3.2, modern bash, and zsh without altering any build semantics.

---

## 3. Caveats

1. **Host Environment Privileges**: Full universal-owner runtime operation requires disabling SIP or setting AMFI boot arguments on macOS; in ad-hoc environments, the script operates in `--debug` or `--release` without requiring kernel modifications.
2. **Swift Package Manager Concurrent Lock**: Multiple simultaneous invocations of `swift build` will wait on `.build` directory locks. The script behaves correctly and waits for the lock to release.
3. **No other caveats**: The fix is minimal (10 lines changed), has zero side effects on production binaries, and is fully verified.

---

## 4. Conclusion

The bash 3.2 array expansion unbound variable edge case in `scripts/build_and_sign.sh` has been resolved and verified across all supported macOS shell environments:
- `/bin/bash ./scripts/build_and_sign.sh --debug` executes cleanly with exit code `0`.
- `/bin/bash ./scripts/build_and_sign.sh --release` executes cleanly with exit code `0`.
- `./scripts/build_and_sign.sh` (Homebrew bash 5.3) and `/bin/zsh ./scripts/build_and_sign.sh` execute cleanly with exit code `0`.
- All 245 unit and integration tests continue to pass with 0 failures.

---

## 5. Verification Method

To independently verify this resolution:

1. **Verify Stock `/bin/bash` 3.2 Debug Build & Sign**:
   ```bash
   cd /Users/barut/OmniBlack
   /bin/bash ./scripts/build_and_sign.sh --debug
   ```
   *Expected Result*: Stages 1 through 5 output `[SUCCESS]`, exit code `0`. No `unbound variable` error.

2. **Verify Stock `/bin/bash` 3.2 Release Build & Sign**:
   ```bash
   cd /Users/barut/OmniBlack
   /bin/bash ./scripts/build_and_sign.sh --release
   ```
   *Expected Result*: Stages 1 through 5 output `[SUCCESS]`, exit code `0`.

3. **Verify Default Zsh Execution**:
   ```bash
   cd /Users/barut/OmniBlack
   /bin/zsh ./scripts/build_and_sign.sh --debug
   ```
   *Expected Result*: Exit code `0`.

4. **Verify Git Diff / Patch Applicability**:
   ```bash
   cd /Users/barut/OmniBlack
   git diff scripts/build_and_sign.sh
   ```
   *Expected Result*: Shows only line 49 (`${BASH_SOURCE[0]:-$0}`) and lines 181-188 (`BUILD_FLAGS=("-c" "$BUILD_CONFIG")` with guarded branch).

5. **Run OmniBlack Test Suite**:
   ```bash
   swift test
   ```
   *Expected Result*: 245 tests in 19 suites pass with 0 errors.
