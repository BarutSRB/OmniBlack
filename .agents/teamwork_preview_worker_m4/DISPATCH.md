# Task Assignment: teamwork_preview_worker_m4

## Identity
- Archetype: teamwork_preview_worker
- Role: Live Window Management & Daemon Tiling Loop Worker
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/
- Project Root: /Users/barut/OmniBlack

## Authoritative User Request & Plans
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/discovery_and_filtering_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/events_and_transactions_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_3/daemon_and_tests_plan.md`

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A forensic auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Write Ownership
You own and have exclusive write permission to:
- `Sources/OmniCore/LiveWindowManager.swift` (New file)
- `Sources/OmniCore/LiveEventCoordinator.swift` (New file, or merged in LiveWindowManager)
- `Sources/omniblackd/main.swift` (Update entrypoint, CLI flags, startup & shutdown wiring)
- `Tests/OmniCoreTests/WindowFilteringMatrixTests.swift` (New test suite)
- `Tests/OmniCoreTests/LiveWindowManagerTests.swift` (New test suite)

## Implementation Objectives
1. **`Sources/OmniCore/LiveWindowManager.swift`**:
   - Implement `LiveWindowManager`:
     - Maintain active manageable windows, floating windows, display workspaces, and active focus.
     - Integrate `DwindleLayoutEngine` (instantiated with `DwindleSettings.default`).
     - Implement the strict 6-layer filter:
       1. Window layer == 0 (normal document windows).
       2. Self-PID exclusion (`ownerPID != getpid()`).
       3. 12-daemon blacklist (`Window Server`, `Dock`, `SystemUIServer`, `ControlCenter`, `NotificationCenter`, `Spotlight`, `Wallpaper`, `TextInputMenuAgent`, `loginwindow`, `AirPlay`, `talagent`, `ShortcutsEvents`).
       4. Geometry & alpha sanity (`bounds.width >= 100 && bounds.height >= 100 && alpha >= 0.1`).
       5. Bundle ID floating exclusions (`com.apple.systempreferences`, `com.apple.archiveutility`, `com.apple.Keychain-Access`, `com.1password.1password`).
       6. AXSubrole inspection (dialogs, sheets, floating panels marked as floating).
     - Implement `discoverWindows(from: [[String: Any]]) -> [CGWindowID]`.
     - Implement event handlers: `handleWindowCreated`, `handleWindowDestroyed`, `handleWindowFocused`, `handleScreenParametersChanged`, `handleDirectionalMove`, `handleSwap`.
     - Calculate target layout bounds in Quartz display coordinates (top-left origin).
     - Retarget `HyprlandPhysicsEngine.animateWindow` and batch into `WindowTransactionContext.setLockedBounds` for atomic 120Hz VBlank commits.
2. **`Sources/OmniCore/LiveEventCoordinator.swift`**:
   - Manage event listening:
     - `NSWorkspace` notifications (`didActivateApplication`, `didLaunchApplication`, `didTerminateApplication`, `didHideApplication`, `didUnhideApplication`).
     - Per-application `AXObserver` registration (`kAXWindowCreatedNotification`, `kAXUIElementDestroyedNotification`, `kAXFocusedWindowChangedNotification`) with clean teardown.
     - Display reconfiguration callbacks (`NSApplication.didChangeScreenParametersNotification`).
3. **`Sources/omniblackd/main.swift`**:
   - Add `--no-tiling` flag to `CLIConfig`, `parseArguments()`, and `printUsage()`.
   - In daemon startup:
     - Check `config.noTiling`. If false, instantiate `LiveWindowManager`, configure screen tiling areas, discover existing on-screen windows, and start `LiveEventCoordinator`.
     - Wire layout changes into `compositorLoop` and `physicsEngine`.
     - In signal handling / shutdown: cleanly stop event coordinator and release observers.
4. **Comprehensive Test Suite in `Tests/OmniCoreTests/`**:
   - Authored in `WindowFilteringMatrixTests.swift` and `LiveWindowManagerTests.swift`.
   - Thoroughly test all 6 filter layers, dictionary parsing, coordinate preservation, lifecycle event dispatch, tree insertions, branch collapses, and concurrent events.
5. **Verification**:
   - Run `swift build` and `swift build -c release` — must compile with 0 warnings under Swift 6 strict concurrency.
   - Run `swift test` and `swift test --sanitize=address` — 100% tests must pass with 0 memory errors or leaks.
6. Deliver report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md`.

## 2026-09-18T12:14:29Z
Implement Milestone 4 (Requirement R1: Daemon Tiling Loop & Live Window Management in omniblackd):
1. Create `Sources/OmniCore/LiveWindowManager.swift`:
   - Concrete `LiveWindowManager` class/actor (and alias `WindowManagerCoordinator` if desired).
   - Strict 6-layer filter:
     Layer 1: layer == 0
     Layer 2: ownerPID != getpid()
     Layer 3: 12-daemon blacklist (Window Server, Dock, SystemUIServer, ControlCenter, NotificationCenter, Spotlight, Wallpaper, TextInputMenuAgent, loginwindow, AirPlay, talagent, ShortcutsEvents)
     Layer 4: geometry & alpha sanity (w >= 100, h >= 100, alpha >= 0.1)
     Layer 5: bundle ID floating rules (com.apple.systempreferences, com.apple.archiveutility, com.apple.Keychain-Access, com.1password.1password)
     Layer 6: AXSubrole inspection (dialogs / sheets -> floating)
   - Initial window enumeration via `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`.
   - Workspace-to-display mapping and Quartz display coordinates preservation (top-left origin).
   - Ingestion of window lifecycle events (`windowCreated`, `windowDestroyed`, `windowFocused`, `directionalMove`, `screenParametersChanged`).
   - Retargeting `HyprlandPhysicsEngine.animateWindow` and atomic 120Hz VBlank batch commits via `WindowTransactionContext.setLockedBounds` (`SLSTransactionCommit`).
2. Create `Sources/OmniCore/LiveEventCoordinator.swift`:
   - Subscribe to `NSWorkspace` notifications (`didActivateApplication`, `didLaunchApplication`, `didTerminateApplication`, `didHideApplication`, `didUnhideApplication`).
   - Manage per-application `AXObserver` registration (`kAXWindowCreatedNotification`, `kAXUIElementDestroyedNotification`, `kAXFocusedWindowChangedNotification`) with clean teardown.
   - Register display reconfiguration notifications.
3. Update `Sources/omniblackd/main.swift`:
   - Add `--no-tiling` flag.
   - In daemon startup: if not `--no-tiling`, instantiate `LiveWindowManager`, configure screen areas, discover existing windows, and start `LiveEventCoordinator`.
   - Wire layout changes to `compositorLoop` and `physicsEngine`.
   - In signal handler / shutdown: clean teardown unregistering observers.
4. Author comprehensive test suites in `Tests/OmniCoreTests/`:
   - `WindowFilteringMatrixTests.swift`: tests all 6 filter layers with synthetic payloads.
   - `LiveWindowManagerTests.swift`: tests discovery, insertions, branch collapse, focus, and display reconfigurations.
5. Verification:
   - Run `swift build` and `swift build -c release` (0 warnings under Swift 6 strict concurrency).
   - Run `swift test` and `swift test --sanitize=address` (100% pass, 0 ASan errors/leaks).
6. Write full handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md`.
Then send a message to parent with the summary and path.

## 2026-09-19T03:14:56Z
Implement Milestone R4 (Restricted & Private SkyLight Hotkey Engine):
1. In Sources/OmniBridge/OmniBridge.c:
   - Separate fn_SLSEventTapCreate (7 arguments with CFStringRef _Nullable tapTarget at arg 2) and fn_SLEventTapCreate (6 arguments) typedefs.
   - Update OmniBridge_CreateEventTap to invoke SLSEventTapCreate with 7 arguments (passing NULL for tapTarget), falling back to SLEventTapCreate with 6 arguments, and finally CGEventTapCreate. This prevents argument shift and memory corruption.
   - Enhance OmniBridge_ResolveSkyLightSymbol to strip leading underscores if passed by callers (since POSIX dlsym requires un-prefixed names).
   - Ensure OmniBridge_SetEventTapTimeout invokes _SLSSetEventTapTimeout(timeoutSeconds) with double in d0 register.
   - Ensure OmniBridge_SetGlobalHotKeyOperatingMode invokes _SLSSetGlobalHotKeyOperatingMode(cid, mode).
2. In Sources/OmniCore/SkyLightHotkeyEngine.swift:
   - Change hotkeyTapEventCallback access level from private to package (or internal) so unit tests in Tests/OmniCoreTests can invoke it directly.
   - Verify that start() sets _SLSSetGlobalHotKeyOperatingMode(connectionID, 0) (kOmniGlobalHotKeyEnable = 0), creates tap at .cgSessionEventTap with .headInsertEventTap and .defaultTap, calls OmniBridge_SetEventTapTimeout(tap, 0.0), adds runloop source to both .commonModes and .defaultMode of main runloop, and auto-recovers on .tapDisabledByTimeout and .tapDisabledByUserInput by re-enabling tap and returning nil (dropping dummy events).
3. In Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:
   - Create a dedicated comprehensive test suite following Explorer 3's blueprint:
     - Test 1: KeyChord string parsing for modifiers, single keys, arrows, symbols, brackets, aliases.
     - Test 2: Event tap callback invocation: simulated keyDown event matching registered chord returns nil (swallowed), unhandled event returns event pointer (pass-through).
     - Test 3: Auto-recovery callback: receiving .tapDisabledByTimeout and .tapDisabledByUserInput triggers reEnableTap() and returns nil (dropping invalid dummy packet).
     - Test 4: Zero timeout and global hotkey operating mode verification via OmniBridge.
     - Test 5: Live hotkey re-binding stress under NSRecursiveLock (loadBindings dynamic swap).
     - Test 6: Action dispatch mapping verification for all 26 default hotkeys.
4. Verify by running:
   - swift test
   - swift build --build-tests -Xswiftc -warnings-as-errors
   - swift build -c release

## 2026-09-19T08:20:35Z
You are teamwork_preview_worker_m4.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.

OBJECTIVE (Milestone M4: Comprehensive Verification & Acceptance Suite):
Perform the full, comprehensive verification and acceptance run for all features implemented across Milestones M0 through M3.

1. Build Verification:
   - Run `swift build` and verify exit code 0, 0 compiler warnings, 0 errors under Swift 6 strict concurrency checks (.swiftLanguageMode(.v6), -strict-concurrency=complete).
   - Run `swift build -c release` and verify exit code 0, 0 warnings, 0 errors.

2. Acceptance Test Suites Verification:
   - Run the specific acceptance test suites required by ORIGINAL_REQUEST.md:
     - `swift test --filter BorderGeometryTests`
     - `swift test --filter WindowVisualTransformTests`
     - `swift test --filter DisplayLinkTimebaseTests`
     - `swift test --filter AnimationCurveTests`
     - `swift test --filter AnimatedLayoutCommitTests`
     - `swift test --filter WindowServerEventObserverTests`
     - `swift test --filter OmniConfigTests`
     - `swift test --filter IPCSocketTests`
     - `swift test --filter Phase4Tests`
     - `swift test --filter SingleBorderConcurrencyAndLeakStressTests`
     - `swift test --filter HardwareDownscaleAdversarialTests`
     - `swift test --filter LiveTilingAndCompositorStressTests`
   - Run the complete repository test suite:
     `swift test --no-parallel`
     Verify 100% of all tests across all test suites pass with 0 failures and 0 regressions. Record the total number of tests and suites.

3. Environment & Diagnostic Probes Verification:
   - Run `swift run omniblackd --check-env` and record the exact output (confirm Hardware Rims API availability).
   - Run `swift run omniblackd --probe-primitives` and record the exact output (confirm Universal Owner claim, test panel translation, scale concat, and foreign window transform validation if applicable).
   - Run `swift run omniblackd msg -h` to verify IPC subcommand help.

4. Documentation & Reporting:
   - Compile all findings, test results, logs, and acceptance criteria evaluations into:
     `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/acceptance_report.md`
   - Write a structured handoff report in `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md`.
   - When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e with your summary.

## 2026-09-22T05:12:29Z
You are teamwork_preview_worker_m4.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md

Detailed architectural and specification reports prepared for you:
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/analysis.md & handoff.md (JSON-RPC methods & engine routing)
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/analysis.md & handoff.md (CLI subcommand intake & main.swift)
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_3/analysis.md & handoff.md (Test architecture & empirical harnesses)

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your Mission:
Implement Milestone M4: CLI & IPC Integration (Features 17, 18).

Exclusive File Write Ownership:
- Sources/OmniCore/IPCSocketServer.swift
- Sources/OmniCore/LiveWindowManager.swift
- Sources/OmniCore/DwindleTree.swift
- Sources/OmniCore/DwindleLayoutEngine.swift
- Sources/OmniCore/NiriRibbon.swift
- Sources/OmniCore/NiriLayoutEngine.swift
- Sources/omniblackd/main.swift
- Tests/OmniCoreTests/IPCSocketServerTests.swift
- Tests/OmniCoreTests/Milestone4IPCChallengerTests.swift

Specific Implementation Instructions:
1. Feature 18 (IPC_SplitRatio & Dynamic Split Ratios):
   - In `DwindleTree.swift`: add `setSplitRatio(windowID: WindowID, ratio: CGFloat)` and ensure `adjustSplitRatio(windowID: WindowID, delta: CGFloat)` triggers layout recomputation.
   - In `DwindleLayoutEngine.swift`: expose `setSplitRatio` and `adjustSplitRatio` methods delegating to the active workspace tree.
   - In `LiveWindowManager.swift`: add `adjustSplitRatio(windowID: WindowID? = nil, delta: CGFloat? = nil, ratio: CGFloat? = nil, animated: Bool = true) -> Bool` routing to `engine` and triggering atomic `applyLayoutToDisplay`.
2. Feature 17 (IPCSocketServer JSON-RPC Methods):
   - In `Sources/OmniCore/IPCSocketServer.swift`: implement all 12 required methods:
     - `toggle_special_workspace`: args `name: String?`, defaults to `"special"`.
     - `move_to_workspace`: args `window_id: WindowID?` (defaults to focused), `workspace: String` (handles `special:<name>` or regular integer/name).
     - `split_ratio`: args `delta: Double?`, `ratio: Double?`, `window_id: WindowID?`.
     - `add_rule`: args `rule: String` (rule string parsed by `WindowRuleV2Engine.parseAndAddRule`).
     - `get_rules`: returns list of active `WindowRuleV2` objects.
     - `set_animation_style`: args `style: String` (parsed by `AnimationStyle.parse(string:)`).
     - `focus_column`: args `direction: String` ("left" | "right").
     - `move_column`: args `direction: String` ("left" | "right").
     - `consume_window`: args `direction: String?` (defaults to "right").
     - `expel_window`: args `direction: String?` (defaults to "right").
     - `set_column_width`: args `width: String` ("1/3", "1/2", "2/3", "1/1", or float).
     - `set_layout`: args `layout: String` ("dwindle" | "ribbon").
   - Support both JSON-RPC 2.0 object params (`"params": { ... }`) and CLI space-delimited fallback strings.
3. Feature 17 (CLI Subcommands in `Sources/omniblackd/main.swift`):
   - In `handleIPCClientCommand(arguments:)`: implement subcommands for:
     - `togglespecialworkspace [name]`
     - `movetoworkspace <workspace>` (e.g. `special:scratch` or `2`)
     - `splitratio <float>` (e.g. `+0.1`, `-0.1`, `0.6`)
     - `windowrulev2 "<rule string>"` (preserve full string including whitespace!)
     - `focus-col <left|right>`
     - `consume-col [left|right]`
     - `expel-col [left|right]`
     - `set-column-width <1/3|1/2|2/3|1/1>`
     - `set-layout <dwindle|ribbon>`
   - Implement 4-tier socket resolution: `--socket <path>` -> `OMNIBLACK_SOCKET` -> `/tmp/omniblack.sock` -> `~/.config/omniblack/omniblack.sock`.
   - Update usage text and exit codes (0 for success, 1 for errors).
4. Tests:
   - Create unit tests in `Tests/OmniCoreTests/IPCSocketServerTests.swift` covering each method, serialization, error codes, and edge cases.
   - Create empirical challenger tests in `Tests/OmniCoreTests/Milestone4IPCChallengerTests.swift` proving proportional frame changes on split ratio adjustments, rules injection, column operations, and socket stress bursts.
5. Verification Commands:
   - Run `swift build` and `swift build -c release` ensuring 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
   - Run `swift test --filter IPCSocketServerTests` and `swift test --filter Milestone4IPCChallengerTests`.
   - Run full repository test suite: `swift test --no-parallel` ensuring 100% pass with exit code 0.
6. Write your comprehensive handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md`.
7. Send a brief message to parent pointing to your handoff report.


