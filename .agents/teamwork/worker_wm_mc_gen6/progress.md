# Progress Log — worker_wm_mc_gen6

- **Last visited**: 2026-09-27T18:43:10Z
- **Current state**: Completed deep reconciliation of `docs/03_mission_control/SPECIFICATION.md` and `docs/03_mission_control/MissionControlCurve.swift`.
- **Milestones achieved**:
  1. Audited Explorer 2 survey report (`survey_report.md`) and handoff report (`handoff.md`).
  2. Verified live binary opcodes on macOS 27.2 Build 26B5091g:
     - `-[WVExpose animationDuration]` at `0x1001cb884` (0.25s) and `0x1001cb87c` (2.00s slow motion).
     - `WSSystemGestureDefaults.primaryGateHysteresis` at `0x1883b5e68` (10.0 pt) and `secondaryGateHysteresis` at `0x1883b5f14` (15.0 pt).
     - `WSSystemGestureDefaults` primary/secondary gate timeouts (500.0 ms) and rolling velocity sample window (150.0 ms).
  3. Reconciled `docs/03_mission_control/MissionControlCurve.swift`:
     - Added ground-truth constants: `primaryGateHysteresis = 10.0`, `primaryGateTimeoutMilliseconds = 500.0`, `secondaryGateHysteresis = 15.0`, `secondaryGateTimeoutMilliseconds = 500.0`, `velocitySampleRollingWindow = 0.150`.
     - Verified under Swift 6 strict concurrency (`swiftc -typecheck -swift-version 6 docs/03_mission_control/MissionControlCurve.swift` -> 0 errors, 0 warnings).
     - Executed all 7 self-tests (`swift docs/03_mission_control/MissionControlCurve.swift --test` -> 100% passed).
  4. Deepened and reconciled `docs/03_mission_control/SPECIFICATION.md`:
     - Updated environment to macOS 27.2 Build 26B5091g alongside 27.0 Build 26A428 with full binary cross-reference table.
     - Documented exact spring parameters ($T_{\text{response}} = 0.25\text{ s}$, $\zeta = 1.00$, $\omega_n = 8\pi$, $k = 64\pi^2$, $c = 16\pi$, $t_{\text{settle}} = 0.400\text{ s}$).
     - Documented Spaces Bar 2x rapid collapse asymmetry ($T_{\text{sb}} = 0.125\text{ s}$, $k_{\text{sb}} = 256\pi^2$, $c_{\text{sb}} = 32\pi$, $t_{\text{settle, sb}} = 0.200\text{ s}$) and perceptual justification.
     - Documented multi-touch gating hysteresis (primary gate 10.0 pt / 500 ms, secondary gate 15.0 pt / 500 ms, rolling window 150 ms).
     - Documented boundary rubber-banding ($c = 0.55$, $d = 0.30$) and 4 boundary invariants.
     - Added formal mathematical proofs of zero-discontinuity velocity handoff ($C^0 / C^1$ continuity, $\Delta v \equiv 0$).
     - Added complete Section 6: Private CGS/SLS APIs (`SLSCopyManagedDisplaySpaces`, `CGSManagedDisplay*`, `CGSSpace*`), Display Transition Transactions (`SLSTransaction*` with ARM64e ABI `x4` pointer convention), and `com.apple.dock.server` MIG routines (96517, 96519, 96528–96538, 96547, 96548, 97008).
     - Removed all speculative placeholders.
