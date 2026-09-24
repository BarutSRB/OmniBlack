# Handoff Report: Survey of Configuration, IPC, Hot Reload, CLI Arguments & Test Architecture (Gen 6)

**Agent**: `teamwork_preview_explorer_survey_gen6_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19  
**Type**: Hard Handoff (Investigation & Blueprint Complete)

---

## 1. Observation

1. **OmniConfig & TOML Parser Implementation**:
   - In `Sources/OmniCore/OmniConfig.swift:1171-1229`, `BorderConfig` currently defines `enabled`, `width` (with aliases `rimWidth`, `borderWidth`), `color` (with aliases `focusedColor`, `activeColor`), `unfocusedColor` (alias `inactiveColor`), `radius` (alias `cornerRadius`), and `followSystemAXBorders`. It lacks `order` and `followWindowRadius` (`follow_window_radius`).
   - In `Sources/OmniCore/OmniConfig.swift:1100-1130`, `insertIntoTable` already supports recursive table hierarchy (e.g. `tablePath + keyPath`). Parsing `[animations.beziers]` and `[animations.springs]` naturally resolves into nested `.table` dictionaries in the parsed AST without requiring modifications to the core tokenizer or table resolver.
   - In `Sources/OmniCore/OmniConfig.swift:1436-1453`, `OmniConfig` aggregates `borders`, `dwindle`, `rules`, and `hotkeys`. It currently lacks an `animations: AnimationConfig` property and does not serialize or decode `[animations]`.

2. **CLI Arguments & Lifecycle**:
   - In `Sources/omniblackd/main.swift:10-30`, `CLIConfig` declares startup flags but does not support `--probe-primitives`, `--target <wid>`, or `--no-animations`.
   - In `Sources/omniblackd/main.swift:354-375`, `--check-env` inspects SIP, AMFI, Universal Owner, and prints:
     `Hardware Rims API: \(omniwm_layer_border_available() ? "AVAILABLE (CALayer.rimColor)" : "UNAVAILABLE (Fallback)")`
   - In `Sources/omniblackd/main.swift:867-891`, `configWatcher.onConfigReloaded` reloads hotkeys, dwindle settings, filter matrix, and border width/radius/color. It does not update window insets (`dwindleSettings.windowInset`), border order/fade duration, or animation curves/motion policy.

3. **IPC Socket Server**:
   - In `Sources/OmniCore/IPCSocketServer.swift:153-200`, `IPCRequest` decodes JSON-RPC and text CLI commands. It does not handle `curve` or `duration` parameters.
   - In `Sources/OmniCore/IPCSocketServer.swift:442-497`, `SystemStateResponse` returns window manager geometry, display info, tab groups, and border configuration, but does not report animation status (`AnimationStatePayload` or `animationsEnabled`).
   - In `Sources/OmniCore/IPCSocketServer.swift:925-1039`, `execute(request:)` supports `ping`, `focus`, `swap`, `move`, `group_tab`, `ungroup_tab`, `cycle_tab`, `select_tab`, `toggle_fullscreen`, `toggle_floating`, `toggle_overview`, `reload_config`, `set_border`, and `get_state`. It does not support `set_animations`.

4. **Existing Test Suites Audit**:
   - `Tests/OmniCoreTests/Phase4Tests.swift:16-47`: tests `HardwareBorderView` layer properties directly on `view.layer`. With the Gen 6 refactor to a dedicated `rimLayer` sublayer with `.continuous` corner curve, checks must inspect `view.rimLayer`.
   - `Tests/OmniCoreTests/Phase4Tests.swift:107, 138` and `SingleBorderConcurrencyAndLeakStressTests.swift:218, 224`: assert `window.frame == rect`. Because `HardwareBorderWindow` will position with `frame = surfaceFrame` (expanded by clearance), assertions must test `window.windowFrame == rect` and `window.frame == surfaceFrame`.
   - `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift:1-495`: tests `WindowTransactionContext.screenTransform` determinants and bounds clamping. It must remain mathematically compatible with `WindowVisualTransform`.
   - `Tests/OmniCoreTests/OmniConfigTests.swift:10-32`: checks `serialized.contains("[borders]")`, `[dwindle]`, `[rules]`, `[[hotkeys]]`. Adding `[animations]` will not break this test as long as existing section strings remain intact.
   - `Tests/OmniCoreTests/LiveTilingAndCompositorStressTests.swift:1-526`: tests `DwindleLayoutEngine.solve` leaf coordinates. Adding `windowInset` to `DwindleSettings` with default `0.0` preserves all existing solved rectangles.

5. **Swift 6 Concurrency & Build Integrity**:
   - `Package.swift:37, 46, 55, 64, 73` specifies `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` across all targets.
   - Running `swift build` compiles cleanly in 0.51s with 0 warnings and 0 errors.

---

## 2. Logic Chain

1. **Configuration Extensibility**:
   - Since `insertIntoTable` in `OmniConfig.swift` handles nested key paths without recursion limit, adding `[animations]`, `[animations.beziers]`, and `[animations.springs]` requires only defining `AnimationConfig`, `CubicBezierConfig`, and `SpringConfig` structs and hooking them into `decode(from:)` and `serialize()`.
   - Providing default initializers with fallback values (`AnimationConfig.default`, `order: "below"`, `followWindowRadius: true`) guarantees that all existing tests and unconfigured TOML files will decode without syntax errors or missing key exceptions.

2. **Hot-Reload Consistency**:
   - Adding `windowInset` to `DwindleSettings` and calculating it via `BorderGeometry.clearance(width: reloaded.borders.width, scale: scale)` during `configWatcher.onConfigReloaded` ensures that leaf window rects in the layout engine reserve border rim space automatically upon config changes.
   - Updating `HardwareBorderManager.order`, `followWindowRadius`, and `fadeDuration`, along with updating `physicsEngine.configuration` dynamically, provides instantaneous hot-reloading without daemon restarts.

3. **IPC & CLI Control**:
   - Extending `IPCRequest` with optional `curve` and `duration` fields and wiring `set_animations` into `execute(request:)` and `processRequestString()` allows both JSON-RPC clients and CLI users (`omniblackd msg set-animations`) to configure animation physics at runtime.
   - Adding `animations: AnimationStatePayload` to `SystemStateResponse` provides full observability into whether animations are enabled, active curves, and whether the compositor loop is currently animating.

4. **Test Maintenance & Coverage**:
   - By updating existing frame checks in `Phase4Tests` and `SingleBorderConcurrencyAndLeakStressTests` to recognize `windowFrame` vs `surfaceFrame`, and layer checks to inspect `rimLayer`, existing tests will pass under the new geometry architecture.
   - By creating the 6 planned test suites (`BorderGeometryTests`, `WindowVisualTransformTests`, `DisplayLinkTimebaseTests`, `AnimationCurveTests`, `AnimatedLayoutCommitTests`, `WindowServerEventObserverTests`), all functional requirements and acceptance criteria in `ORIGINAL_REQUEST.md` (lines 198–209) are independently verifiable.

---

## 3. Caveats

- **Mach Timebase on Intel vs Apple Silicon**: On Apple Silicon, `mach_timebase_info` is typically 125/3 (24 MHz), whereas on Intel it is 1/1 (1 GHz). `OmniBridge_HostTimeToSeconds` must use `mach_timebase_info` dynamically rather than hardcoding conversion factors.
- **Display Link Threading**: Display link callbacks fire on a high-priority CoreVideo kernel thread. Any mutation to `HardwareBorderManager` or `NSView` from frame commit callbacks must dispatch asynchronously to `@MainActor`.
- **System AX Show Borders**: When `followSystemAXBorders` is enabled, user changes in macOS System Settings take precedence over TOML border width.

---

## 4. Conclusion

The configuration, CLI, IPC, and test architecture of OmniBlack can be extended to support Gen 6 physical rims and Hyprland-style animations with zero regressions, full backward compatibility, and complete Swift 6 strict concurrency compliance.

The detailed implementation blueprints, data schemas, CLI arguments, IPC signatures, and test case specifications have been authored to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md`.

---

## 5. Verification Method

To independently verify the survey observations and implementation readiness:

1. **Verify Source References**:
   - `view_file` on `Sources/OmniCore/OmniConfig.swift:1170-1230` (BorderConfig).
   - `view_file` on `Sources/omniblackd/main.swift:10-125` (CLI arguments).
   - `view_file` on `Sources/OmniCore/IPCSocketServer.swift:442-535` (SystemStateResponse).
   - `view_file` on `Sources/OmniBridge/OmniBridge.c:1425-1440` (Display link timebase).

2. **Verify Build Integrity**:
   ```bash
   swift build
   ```
   *Expected output*: Build complete with 0 warnings and 0 errors under Swift 6 mode.

3. **Verify Target Report**:
   Inspect `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md` for the full schema and blueprint.
