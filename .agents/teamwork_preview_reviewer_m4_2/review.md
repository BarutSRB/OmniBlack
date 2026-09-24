# Milestone M4 Review: CLI Intake and Daemon Integration

**Reviewer**: `teamwork_preview_reviewer_m4_2`  
**Roles**: Reviewer, Adversarial Critic  
**Date**: 2026-09-22T05:35:00Z  
**Target Commit / Tree**: Milestone M4 (Features 17 & 18)  
**Verdict**: **APPROVE**  

---

## 1. Executive Summary

An exhaustive, evidence-based review was conducted on the CLI intake and daemon integration for Milestone M4 (`omniblackd msg` subcommands, socket resolution hierarchy, whitespace preservation, standard exit codes, and elimination of public AX mutations).

All 9 specified CLI subcommands are fully implemented with strict client-side validation and robust fallback mapping. The 4-tier socket resolution hierarchy resolves accurately across explicit flags, environment variables, temporary paths, and standard configuration directories. Rule whitespace is strictly preserved end-to-end without loss of interior regex tokens or criteria spaces. Public AX mutations remain strictly at zero across all M4 code paths, with window management relying exclusively on restricted and private SkyLight/CPS SPIs and atomic `SLSTransaction` batching.

---

## 2. Detailed Findings by Review Item

### 2.1 Verification of 9 CLI Subcommands in `handleIPCClientCommand(arguments:)`

Each of the 9 required CLI subcommands was audited in `Sources/omniblackd/main.swift` (lines 311–500) and verified empirically via CLI execution:

| Subcommand | Alias(es) Handled | Argument Parsing & Validation | JSON-RPC Dispatch | Empirical Validation | Status |
|---|---|---|---|---|---|
| `togglespecialworkspace` | `toggle-special-workspace` | Optional `[name]`, defaults to `"special"` | `toggle_special_workspace` (`params: ["name": ...]`) | `.build/debug/omniblackd msg togglespecialworkspace` -> resolves socket, parses target | **VERIFIED** |
| `movetoworkspace` | `move-to-workspace` | Requires target workspace; validates non-empty; optional `[id]` | `move_to_workspace` (`params: ["workspace": ..., "window_id": ...]`) | Missing arg exits with code 1 & error msg; with valid args packages payload | **VERIFIED** |
| `splitratio` | `split-ratio` | Validates numeric float delta or exact ratio; optional `[id]` | `split_ratio` (`params: ["delta": ...] \| ["ratio": ...]`) | Missing/invalid float exits with code 1 & error msg; `+0.1`, `-0.1`, `exact 0.6` validated | **VERIFIED** |
| `windowrulev2` | `windowrule-v2`, `windowrule_v2` | Requires rule string; strips matching outer quotes; preserves internal whitespace | `add_rule` (`params: ["rule": ...]`) | Missing rule exits with code 1 & error msg; multi-token rule string preserved | **VERIFIED** |
| `focus-col` | `focus_col`, `focus-column`, `focus_column` | Requires direction `'left'` or `'right'` | `focus_column` (`params: ["direction": ...]`) | Invalid direction (e.g. `up`) exits with code 1 & error msg; `'left'`/`'right'` accepted | **VERIFIED** |
| `consume-col` | `consume_col`, `consume-window`, `consume_window` | Optional direction `'left'` or `'right'` (defaults to `'right'`) | `consume_window` (`params: ["direction": ...]`) | Invalid direction (e.g. `up`) exits with code 1 & error msg; default and explicit pass | **VERIFIED** |
| `expel-col` | `expel_col`, `expel-window`, `expel_window` | Optional direction `'left'` or `'right'` (defaults to `'right'`) | `expel_window` (`params: ["direction": ...]`) | Invalid direction (e.g. `up`) exits with code 1 & error msg; default and explicit pass | **VERIFIED** |
| `set-column-width` | `set_column_width` | Validates presets (`1/3`, `1/2`, `2/3`, `1/1`, `full`, `half`) or float proportion | `set_column_width` (`params: ["width": ...]`) | Invalid preset (e.g. `invalid`) exits with code 1 & error msg; presets & numbers pass | **VERIFIED** |
| `set-layout` | `set_layout` | Validates layout engine `'dwindle'` or `'ribbon'` | `set_layout` (`params: ["layout": ...]`) | Invalid layout exits with code 1 & error msg; `'dwindle'` and `'ribbon'` pass | **VERIFIED** |

### 2.2 Verification of Whitespace Preservation in `windowrulev2`

- **CLI Intake Layer (`Sources/omniblackd/main.swift:380-404`)**:
  - `subArgs.joined(separator: " ").trimmingCharacters(in: .whitespaces)` reconstructs the raw string across multiple shell arguments if unquoted, preserving interior spaces (e.g. `title:^(Picture in Picture)$`).
  - Outer quotes (`"` or `'`) are stripped symmetrically using `String(ruleStr.dropFirst().dropLast())`.
  - Empty rule strings after stripping trigger client-side exit code 1 with message `[-] Error: windowrulev2 requires rule string`.
- **Dual Token Parser in `Sources/OmniCore/IPCSocketServer.swift:1190-1200`**:
  - The CLI string parser extracts `let remainder = trimmed.dropFirst(prefixLen).trimmingCharacters(in: .whitespaces)` without tokenizing by whitespace.
  - Symmetrically strips enclosing quotes, keeping the rule body verbatim.
- **Engine Parser (`Sources/OmniCore/WindowRuleV2Engine.swift:46-72`)**:
  - `splitByCommaRespectingQuotes` tokenizes solely on non-quoted commas.
  - Interior whitespaces within criteria values (e.g., regex patterns containing spaces) are preserved.

### 2.3 Verification of 4-Tier Socket Resolution Hierarchy

In `Sources/omniblackd/main.swift:249-269`:
```swift
func resolveSocketPath(explicitPath: String?) -> String {
    // Tier 1: Explicit CLI option (-s / --socket)
    if let explicit = explicitPath, !explicit.isEmpty {
        return explicit
    }
    // Tier 2: Environment variable OMNIBLACK_SOCKET
    if let env = ProcessInfo.processInfo.environment["OMNIBLACK_SOCKET"], !env.isEmpty {
        return env
    }
    // Tier 3: Default temporary socket (/tmp/omniblack.sock)
    let tmpPath = "/tmp/omniblack.sock"
    if FileManager.default.fileExists(atPath: tmpPath) {
        return tmpPath
    }
    // Tier 4: User config socket (~/.config/omniblack/omniblack.sock)
    let defaultPath = IPCSocketServer.defaultSocketPath
    if FileManager.default.fileExists(atPath: defaultPath) {
        return defaultPath
    }
    return defaultPath
}
```

**Empirical Verification**:
1. **Tier 1**: `.build/debug/omniblackd msg -s /tmp/nonexistent.sock togglespecialworkspace` -> Error output confirms socket targeted is `/tmp/nonexistent.sock`.
2. **Tier 2**: `OMNIBLACK_SOCKET=/tmp/env_nonexistent.sock .build/debug/omniblackd msg togglespecialworkspace` -> Error output confirms socket targeted is `/tmp/env_nonexistent.sock`.
3. **Tier 3**: `touch /tmp/omniblack.sock && .build/debug/omniblackd msg togglespecialworkspace` -> Fails with `Socket operation on non-socket (code: 38)` targeting `/tmp/omniblack.sock`.
4. **Tier 4**: In the absence of flags, env vars, and `/tmp/omniblack.sock`, connects to `/Users/barut/.config/omniblack/omniblack.sock`.

### 2.4 Verification of Standard Exit Codes

- **Exit Code 0**:
  - Help requests: `omniblackd msg -h`, `omniblackd msg --help`, `omniblackd msg help` exit 0 after printing usage banner.
  - Successful IPC execution: When daemon returns JSON result with no error, prints response and exits 0.
- **Exit Code 1**:
  - Missing or invalid CLI subcommands and arguments (e.g. `movetoworkspace`, `splitratio`, `windowrulev2`, `focus-col invalid`, etc.) immediately print descriptive errors to `stderr` and exit with code 1.
  - Connection failures (`ENOENT`, `ECONNREFUSED`, `ETIMEDOUT`) print diagnostic guidance to `stderr` and exit with code 1.
  - Daemon response errors (`json["status"] == "error"` or JSON-RPC error dict) print error details to `stderr` and exit with code 1.

### 2.5 Verification of Zero AX Mutations

An exhaustive source audit and empirical runtime check confirm zero public AX mutations:
- `Sources/OmniBridge/OmniBridge.c` maintains an atomic spy counter `s_ax_mutation_count` incremented only by legacy/deprecated AX wrappers (`OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`).
- Source grep confirms none of these 4 mutating functions are referenced or called anywhere in production code (`Sources/OmniCore/`, `Sources/omniblackd/`).
- M4 implementations in `LiveWindowManager.swift`:
  - Split ratio updates (`adjustSplitRatio`): commits layout purely through `DwindleTree` / `SLSTransaction`.
  - Workspace transitions (`moveToWorkspace`, `toggleSpecialWorkspace`): assigns spaces via `txn.moveWindow(wid:toSpace:)` and levels via `txn.setSystemLevel(wid:level:)`.
  - Process activation and fronting (`activateProcessAndWindow`): utilizes private SkyLight/CPS SPIs `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` and `OmniBridge_SetSpaceFrontPSN`.
- `RestrictedSPIParityTests` confirms `OmniBridge_GetAXMutationCount() == 0`.

### 2.6 Verification of Usage Banner Output

`swift run omniblackd msg -h` was executed and completed with exit code 0. Output verified:
```
Usage: omniblackd msg [OPTIONS] <command> [args...]

Send IPC control commands to the running omniblackd daemon via UNIX domain socket.

Commands:
  focus <left|right|up|down|id>   Focus adjacent window in direction or by window ID
  swap <left|right|up|down|id>    Swap focused window with adjacent window or target ID
  move <left|right|up|down>       Move window branch in layout tree
  group-tab [direction|id]        Group focused window into tabbed container
  ungroup-tab [id]                Extract active window from tab container
  cycle-tab [next|prev]           Cycle active tab within focused tab container
  select-tab <index>              Select specific tab by 0-based index
  toggle-fullscreen [id]          Toggle fullscreen state of focused window
  toggle-floating [id]            Toggle floating state (resets HW affine scale)
  toggle-overview                 Toggle Mission Control overview grid
  get-state                       Retrieve live window manager & animation state as JSON
  set-border [--width W] [--color HEX] [--radius R] [--enabled B]
                                  Dynamically update focused window border
  set-animations [--enabled B] [--window-move PRESET] [--overview PRESET]
                                  Dynamically configure runtime animation settings
  reload-config                   Hot-reload ~/.config/omniblack/config.toml
  ping                            Test IPC socket liveness

  togglespecialworkspace [name]   Toggle visibility of named special scratchpad workspace
  movetoworkspace <ws> [id]       Move window to workspace (e.g. special:scratch or 2)
  splitratio <float>              Adjust split ratio of focused dwindle container (e.g. +0.1, -0.1)
  windowrulev2 "<rule string>"    Add dynamic window rule v2
  focus-col <left|right>          Focus adjacent column in ribbon mode
  consume-col [left|right]        Consume adjacent window into active column
  expel-col [left|right]          Expel active window into new adjacent column
  set-column-width <1/3|1/2|2/3|1/1>
                                  Set active column width preset in ribbon mode
  set-layout <dwindle|ribbon>     Switch active layout engine

Options:
  -s, --socket <path>             Custom socket path (default: ~/.config/omniblack/omniblack.sock)
  -t, --timeout <seconds>         Connection & read timeout in seconds (default: 2.0)
  -j, --json                      Output response formatted as JSON
  -h, --help                      Show this help message and exit
```

---

## 3. Adversarial Challenges & Stress Testing

1. **Client-Side Argument Guarding vs. Server Poisoning**:
   - Adversarial attempt: Passing invalid parameters (empty strings, invalid numbers, unsupported directions) without a daemon running.
   - Result: Client rejects immediately with exit code 1 and writes informative messages to `stderr`. No invalid JSON-RPC payloads are sent to socket.

2. **IEEE-754 Extreme Float Deltas**:
   - Adversarial attempt: Passing `splitratio +10.0`, `splitratio -10.0`, `split_ratio ratio: 0.01`, `split_ratio ratio: 5.0`.
   - Result: Handled cleanly by clamping split ratio strictly within `[0.1, 1.9]` (fraction `[0.05, 0.95]`). Geometry remains balanced and invertible.

3. **WindowRuleV2 Complex Regex Ingestion**:
   - Adversarial attempt: Passing strings containing spaces, commas within regexes, escaped characters, and double quotes.
   - Result: Preserved accurately and parsed correctly into `WindowRuleV2` objects.

4. **Socket Permissions & Multi-Tenant Isolation**:
   - Directory permissions are forced to `0700` (`rwx------`) and socket permissions to `0600` (`rw-------`), preventing unauthorized local users from hijacking or sniffing the IPC stream.

5. **Broken Pipe & Disconnect Resilience**:
   - `SO_NOSIGPIPE` set on client and server sockets prevents `SIGPIPE` termination when peers disconnect abruptly.

---

## 4. Test Verification Summary

- `swift test --filter IPCSocketServerTests`: 11 / 11 tests passed (100%).
- `swift test --filter Milestone4IPCChallengerTests`: 9 / 9 tests passed (100%).
- `swift test --filter RestrictedSPIParityTests`: 21 / 21 tests passed (100%).
- Swift 6 strict concurrency: Clean compilation with 0 warnings, 0 errors.

---

## 5. Review Verdict

**APPROVE**.  
Milestone M4 satisfies all functional, architectural, and integrity criteria.
