# BRIEFING — 2026-09-18T13:23:45Z

## Mission
Inspect and resolve the stock macOS /bin/bash (3.2) array expansion unbound variable edge case in scripts/build_and_sign.sh under --debug and formulate the verified fix.

## 🔒 My Identity
- Archetype: explorer
- Roles: Shell Script Stock Bash Compatibility Specialist, Explorer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: Milestone 6 Packaging & Hardening

## 🔒 Key Constraints
- Read-only investigation — do NOT modify source code directly; formulate exact changes in plan, diff patch, and handoff files in own folder.
- Maintain compatibility with macOS stock `/bin/bash` 3.2 and modern shells (`/bin/zsh`, bash 5).
- Ensure strict compliance with `set -euo pipefail`.

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: not yet

## Investigation State
- **Explored paths**: `scripts/build_and_sign.sh`, `scripts/install.sh`, `scripts/dock_unload.sh`, `scripts/sign_entitled_poc.sh`, `teamwork_preview_reviewer_m6_2/handoff.md`, `ORIGINAL_REQUEST.md`.
- **Key findings**:
  1. Bash 3.2 treats empty arrays under `set -u` as unbound variables. Expanding `${BUILD_FLAGS[*]}` or `"${BUILD_FLAGS[@]}"` throws `BUILD_FLAGS[*]: unbound variable` or `BUILD_FLAGS[@]: unbound variable` when `BUILD_FLAGS=()`.
  2. In `scripts/build_and_sign.sh`, lines 181-187 initialize `BUILD_FLAGS=()` and only append `("-c" "release")` if `BUILD_CONFIG == "release"`. Under `--debug`, `BUILD_FLAGS` remains empty, causing line 186 to fail with exit code 1 under `/bin/bash`.
  3. Setting `BUILD_FLAGS=("-c" "$BUILD_CONFIG")` ensures `BUILD_FLAGS` is always populated with the build configuration, aligning with line 192 (`swift build -c "$BUILD_CONFIG" --show-bin-path`).
  4. Adding defensive guards (`if [ ${#BUILD_FLAGS[@]} -gt 0 ]` and `${BUILD_FLAGS[*]:-}`) ensures complete immunity to empty array expansions under bash 3.2 and `set -u`.
- **Unexplored areas**: None. Reproduction and solution verified under `/bin/bash` 3.2.

## Key Decisions Made
- Use both explicit configuration initialization `BUILD_FLAGS=("-c" "$BUILD_CONFIG")` and defensive length checks `if [ ${#BUILD_FLAGS[@]} -gt 0 ]` to eliminate the error under `/bin/bash ./scripts/build_and_sign.sh --debug`.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/shell_compat_plan.md` — Detailed root cause analysis, compatibility matrix, and proposed patch.
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/scripts_build_and_sign_bash32.patch` — Unified diff patch for scripts/build_and_sign.sh.
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/handoff.md` — 5-component handoff report.
