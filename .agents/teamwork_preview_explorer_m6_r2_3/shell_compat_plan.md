# Shell Compatibility Plan & Root Cause Analysis

**Document**: `shell_compat_plan.md`  
**Agent**: `teamwork_preview_explorer_m6_r2_3`  
**Role**: Shell Script Stock Bash Compatibility Specialist  
**Target File**: `/Users/barut/OmniBlack/scripts/build_and_sign.sh`  
**Scope**: macOS Stock `/bin/bash` (3.2.57), Modern Bash (5.3), and macOS Default `/bin/zsh` (5.9) Compatibility under `set -euo pipefail`.

---

## 1. Executive Summary

During Milestone 6 code-signing and packaging pipeline validation, Reviewer 2 identified an adversarial shell edge case:
```
Running /bin/bash ./scripts/build_and_sign.sh --debug
Result: Exit code 1.
Output: ./scripts/build_and_sign.sh: line 186: BUILD_FLAGS[*]: unbound variable
```
While production release packaging (`./scripts/build_and_sign.sh --release`) succeeded cleanly across all shells, running `--debug` under Apple's stock `/bin/bash` (version 3.2.57(1)-release, shipped in `/bin/bash` on macOS Sonoma/Sequoia) triggered an unbound variable error due to empty array expansion under `set -u`.

This plan details the exact root cause, bash version behavioral differences, resolution design, and multi-shell verification.

---

## 2. Root Cause Analysis

### 2.1 The Bash 3.2 `set -u` Array Expansion Quirk

In GNU Bash 3.2 (licensed under GPLv2 and frozen as Apple's default `/bin/bash` since OS X Lion), enabling `set -u` (`set -o nounset`) treats an empty array as an unbound variable:

```bash
/bin/bash -c 'set -eu; a=(); echo "${a[*]}"'
# Output: /bin/bash: a[*]: unbound variable (Exit code 1)

/bin/bash -c 'set -eu; a=(); echo "${a[@]}"'
# Output: /bin/bash: a[@]: unbound variable (Exit code 1)
```

In contrast:
- **GNU Bash 4.4+ and 5.x** (e.g. `/opt/homebrew/bin/bash` 5.3):
  An empty array `a=()` expands to 0 positional arguments without raising an unbound variable error under `set -u`.
- **Bash 3.2 Workaround Pitfall (`"${a[@]:-}"`)**:
  Attempting `"${a[@]:-}"` when `a` is empty evaluates to a single empty string `""` argument (`count: 1`). When passed to commands like `swift build "${BUILD_FLAGS[@]:-}"`, this caused `error: Unexpected argument ''`.
- **Bash 3.2 Safe Array Length Check**:
  Evaluating array length `${#a[@]}` on an empty array under `set -u` evaluates safely to `0` without error:
  ```bash
  /bin/bash -c 'set -eu; a=(); echo "len: ${#a[@]}"'
  # Output: len: 0 (Exit code 0)
  ```

### 2.2 Mechanism of the Failure in `scripts/build_and_sign.sh`

Lines 181–188 of `scripts/build_and_sign.sh` prior to this fix:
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

1. When `--debug` is specified, `BUILD_CONFIG="debug"`.
2. Line 182 initializes `BUILD_FLAGS=()`.
3. Line 183 condition `[ "$BUILD_CONFIG" = "release" ]` evaluates to false.
4. `BUILD_FLAGS` remains an empty array `()`.
5. Line 187 evaluates `${BUILD_FLAGS[*]}` inside `log_info`. Under `/bin/bash` with `set -u`, this triggers:
   `BUILD_FLAGS[*]: unbound variable` and exits immediately with code 1.
6. Even if line 187 were commented out, line 188 `swift build "${BUILD_FLAGS[@]}"` would immediately trigger `BUILD_FLAGS[@]: unbound variable`.

---

## 3. The Resolution

### 3.1 Design Principles
1. **Explicit Build Configuration**: Unconditionally initialize `BUILD_FLAGS` with `-c "$BUILD_CONFIG"`. This guarantees `BUILD_FLAGS` is always populated with valid arguments for `swift build`, matching line 192 (`swift build -c "$BUILD_CONFIG" --show-bin-path`).
2. **Defensive Guarding**: Guard array expansion with `if [ ${#BUILD_FLAGS[@]} -gt 0 ]`. Even if future additions result in an empty array, it branches to an unflagged `swift build` call rather than expanding an empty array.
3. **Shell Portability (SCRIPT_DIR)**: Use `${BASH_SOURCE[0]:-$0}` at line 49 to allow the script to execute cleanly when sourced or invoked via alternative shells like `/bin/zsh`.

### 3.2 Target Implementation

#### Change 1: Line 49 — SCRIPT_DIR fallback
```bash
# Before:
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# After:
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
```

#### Change 2: Lines 181–188 — Guarded Array Initialization and Execution
```bash
# Before:
    BUILD_FLAGS=()
    if [ "$BUILD_CONFIG" = "release" ]; then
        BUILD_FLAGS+=("-c" "release")
    fi

    log_info "Executing: swift build ${BUILD_FLAGS[*]}"
    (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")

# After:
    BUILD_FLAGS=("-c" "$BUILD_CONFIG")

    if [ ${#BUILD_FLAGS[@]} -gt 0 ]; then
        log_info "Executing: swift build ${BUILD_FLAGS[*]}"
        (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
    else
        log_info "Executing: swift build"
        (cd "$REPO_ROOT" && swift build)
    fi
```

---

## 4. Verification Matrix

All test cases were executed directly on macOS Sonoma/Sequoia against `/Users/barut/OmniBlack/scripts/build_and_sign.sh`:

| Shell Environment | Command | Mode | Result | Notes |
|---|---|---|---|---|
| **Apple Stock `/bin/bash` (3.2.57)** | `/bin/bash ./scripts/build_and_sign.sh --debug` | Debug | **PASS (Exit 0)** | All 5 stages succeeded. Binaries signed & verified in `.build/out/Products/Debug`. |
| **Apple Stock `/bin/bash` (3.2.57)** | `/bin/bash ./scripts/build_and_sign.sh --release` | Release | **PASS (Exit 0)** | All 5 stages succeeded. Binaries signed & verified in `.build/out/Products/Release`. |
| **Apple Stock `/bin/bash` (3.2.57)** | `/bin/bash ./scripts/build_and_sign.sh --skip-build` | Existing | **PASS (Exit 0)** | Pre-flight, signing, verification, sanity check all pass. |
| **Homebrew Bash (5.3)** | `./scripts/build_and_sign.sh --debug` | Debug | **PASS (Exit 0)** | Clean build and verification under default PATH. |
| **Homebrew Bash (5.3)** | `./scripts/build_and_sign.sh --release` | Release | **PASS (Exit 0)** | Clean build and verification under default PATH. |
| **Apple Stock `/bin/zsh` (5.9)** | `/bin/zsh ./scripts/build_and_sign.sh --debug` | Debug | **PASS (Exit 0)** | Fallback `${BASH_SOURCE[0]:-$0}` ensures seamless zsh execution. |
| **Apple Stock `/bin/zsh` (5.9)** | `/bin/zsh ./scripts/build_and_sign.sh --release` | Release | **PASS (Exit 0)** | Clean release build and signing under zsh. |

---

## 5. Unified Diff Reference

The complete patch is saved at:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/scripts_build_and_sign_bash32.patch`

```diff
diff --git a/scripts/build_and_sign.sh b/scripts/build_and_sign.sh
index df18507..2d78073 100755
--- a/scripts/build_and_sign.sh
+++ b/scripts/build_and_sign.sh
@@ -46,7 +46,7 @@ log_warn()    { echo "${YELLOW}[WARNING]${RESET} $*" >&2; }
 log_error()   { echo "${RED}[ERROR]${RESET} $*" >&2; }
 log_step()    { echo -e "\n${BOLD}${BLUE}==>${RESET} ${BOLD}$*${RESET}"; }
 
-SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
+SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
 REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
 
 # ------------------------------------------------------------------------------
@@ -178,18 +178,20 @@ fi
 
 if [ "$SKIP_BUILD" -eq 0 ]; then
     log_step "Stage 2: Compiling Binaries ($BUILD_CONFIG mode)"
-    BUILD_FLAGS=()
-    if [ "$BUILD_CONFIG" = "release" ]; then
-        BUILD_FLAGS+=("-c" "release")
-    fi
+    BUILD_FLAGS=("-c" "$BUILD_CONFIG")
 
-    log_info "Executing: swift build ${BUILD_FLAGS[*]}"
-    (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
+    if [ ${#BUILD_FLAGS[@]} -gt 0 ]; then
+        log_info "Executing: swift build ${BUILD_FLAGS[*]}"
+        (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
+    else
+        log_info "Executing: swift build"
+        (cd "$REPO_ROOT" && swift build)
+    fi
     log_success "Swift build completed successfully."
 fi
 
 # Locate built products
-BIN_DIR="$(cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]:-}" --show-bin-path)"
+BIN_DIR="$(cd "$REPO_ROOT" && swift build -c "$BUILD_CONFIG" --show-bin-path)"
 TARGETS=("omniblackd" "omniblack-watchdog")
 
 for target in "${TARGETS[@]}"; do
```
