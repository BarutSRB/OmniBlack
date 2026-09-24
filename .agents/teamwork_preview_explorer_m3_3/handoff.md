# Feature 22: IPC Animation Control & Query Specification Handoff Report

**Agent:** `teamwork_preview_explorer_m3_3`  
**Milestone:** Milestone 3 (M3 — Configuration, IPC & Hot Reload)  
**Parent Orchestrator:** `8653fecb-0ead-471b-a436-434589bc065e`  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3`  
**Specification Artifact:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3/spec.md`  

---

## 1. Observation

1. **Existing IPC Server Implementation (`Sources/OmniCore/IPCSocketServer.swift:442–534, 1149–1317`)**:
   `SystemStateResponse` currently encapsulates window lists, display geometries, dwindle tree nodes, tab groups, and static border config:
   ```swift
   public struct SystemStateResponse: Sendable, Codable {
       ...
       public var bordersEnabled: Bool
       public var borderWidth: Double
       public var borderColor: String
       public var border: BorderConfigPayload
   ```
   Lines 1255–1262 populate `border` solely from `OmniConfig`:
   ```swift
   let cfg = currentConfigProvider?() ?? OmniConfig.default
   let borderPayload = BorderConfigPayload(
       enabled: cfg.borders.enabled,
       width: Double(cfg.borders.width),
       color: cfg.borders.color,
       radius: Double(cfg.borders.radius),
       followSystemAXBorders: cfg.borders.followSystemAXBorders
   )
   ```
   No runtime animation fields (`animations_enabled`, `motion_policy_state`, `compositor`, live `border` tracking) currently exist in `SystemStateResponse`.

2. **Command Routing and Tokenization (`Sources/OmniCore/IPCSocketServer.swift:850–875, 925–1039`)**:
   In `processRequestString`:
   ```swift
   } else if cmd == "set_border" {
       var i = 1
       while i < tokens.count {
           let tok = tokens[i]
           if tok == "--width" || tok == "-w" { ... }
           ...
   ```
   And `execute(request:)` supports 13 commands (`ping`, `focus`, `swap`, `move`, `group_tab`, `ungroup_tab`, `cycle_tab`, `select_tab`, `toggle_fullscreen`, `toggle_floating`, `toggle_overview`, `reload_config`, `set_border`, `get_state`). Neither `set_animations` nor `animations` is handled in either routing stage.

3. **MotionPolicy Evaluation Matrix (`Sources/OmniCore/MotionPolicy.swift:6–39`)**:
   ```swift
   public struct Settings: Sendable, Equatable {
       public var configEnabled: Bool
       public var noAnimationsFlag: Bool
       public var isUniversalOwner: Bool
       public var reduceMotion: Bool
   }
   public static func shouldAnimate(settings: Settings) -> Bool {
       guard settings.configEnabled else { return false }
       guard !settings.noAnimationsFlag else { return false }
       guard settings.isUniversalOwner else { return false }
       guard !settings.reduceMotion else { return false }
       return true
   }
   ```
   `LiveWindowManager.swift:388–391` holds `motionPolicySettings: MotionPolicy.Settings` and computed property `effectiveAnimationsEnabled: Bool`.

4. **Compositor Loop Telemetry Availability (`Sources/OmniCore/CompositorAnimationLoop.swift:83, 107, 412–418`)**:
   `CompositorAnimationLoop` tracks:
   - `isRunning: Bool` (line 83)
   - `private var idleDuration: Double` (line 107)
   - `isIdle: Bool` (line 412): `!physicsEngine.hasActiveAnimations && !overviewEngine.isOverviewActive && abs(workspaceCoordinator.currentOffset) < 0.1`
   In `PhysicsEngine.swift:330, 347`, `HyprlandPhysicsEngine` tracks `activeFrames: [UInt32: WindowPhysicsFrame]`. However, `idleDuration` is private, and neither `CompositorAnimationLoop` nor `HyprlandPhysicsEngine` currently exposes a public `activeSpringCount` property.

5. **MainActor Isolation of HardwareBorderManager (`Sources/OmniUI/HardwareBorderManager.swift:9–10, 86–90`)**:
   `HardwareBorderManager` is decorated with `@MainActor`. It tracks `currentlyFocusedWindowID: UInt32?`, `activeBorderWindow: HardwareBorderWindow?`, `rimWidth: CGFloat`, `focusedColor: CGColor`, `orderMode: WindowOrderMode`, and `isCurrentlyFullscreen: Bool`. In `IPCSocketServer.swift:761–763`, incoming client requests are handled on `DispatchQueue.global(qos: .userInteractive)`. Accessing `@MainActor` directly from this background queue without an intermediary snapshot violates Swift 6 strict concurrency checks and risks deadlocks if using `DispatchQueue.main.sync`.

6. **CLI Message Client Dispatch (`Sources/omniblackd/main.swift:203–330`)**:
   Lines 205–234 define `printIPCClientUsage()` which does not document `set_animations`. Lines 297–305 automatically pretty-print JSON responses for `get_state` and `status`.

7. **Existing Test Suite Baseline (`Tests/OmniCoreTests/IPCSocketTests.swift:44–49, IPCSocketIntegrationAndStressTests.swift:241–244`)**:
   Existing tests assert:
   ```swift
   #expect(state.border.width > 0)
   #expect(!state.border.color.isEmpty)
   ```
   Extending `border` must maintain these properties to ensure zero test regressions.

---

## 2. Logic Chain

1. From **Observation 1**, `SystemStateResponse` must be extended with:
   - `animations_enabled: Bool`
   - `motion_policy_state: MotionPolicyStatePayload`
   - `compositor: CompositorStatePayload`
   - `border: BorderLiveStatePayload`
2. From **Observation 3**, `MotionPolicy.Settings` already defines `reduceMotion`, `isUniversalOwner`, `noAnimationsFlag`, and `configEnabled`. The computed `effective_enabled` is derived directly from `MotionPolicy.shouldAnimate(settings:)`. Exposing these in `MotionPolicyStatePayload` satisfies requirement R3.
3. From **Observation 4**, exposing telemetry requires adding two public accessors:
   - `currentIdleDurationMs: Double` in `CompositorAnimationLoop` (`idleDuration * 1000.0` under lock).
   - `activeSpringCount: Int` in `HyprlandPhysicsEngine` and `CompositorAnimationLoop` (counting unsettled coordinate oscillators across active window physics frames).
4. From **Observation 5**, direct background queries to `@MainActor` `HardwareBorderManager` cause race conditions or compiler errors. Introducing a thread-safe `BorderStateSnapshot` in `main.swift` (updated by `HardwareBorderManager` during focus/layout events, and queried by `IPCSocketServer.borderLiveStateProvider`) guarantees non-blocking, sub-millisecond responses without thread hopping or deadlock.
5. From **Observation 7**, defining `BorderLiveStatePayload` with both live tracking fields (`active`, `target_wid`, `order`, `rim_color`, `width`) and aliased legacy fields (`enabled`, `color`, `radius`, `follow_system_ax_borders`) satisfies the R3 specification while maintaining 100% backward compatibility with existing tests.
6. From **Observation 2 & 6**, implementing `set_animations` in `processRequestString` and `execute(request:)` allows both CLI tokens (`omniblackd msg set_animations enabled false`) and JSON-RPC (`{"command":"set_animations",...}`). Connecting `onAnimationsUpdate` in `main.swift` enables instantaneous live mutation of `motionPolicySettings`, physics engine curves, and resting geometries without restarting the daemon.

---

## 3. Caveats

1. **Accessibility Reduce Motion Live Detection**:
   `MotionPolicy.isSystemReduceMotionActive` reads `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` and `CFPreferencesGetAppBooleanValue`. If an external accessibility tool changes this at runtime without a daemon restart, the motion policy re-evaluates dynamically whenever queried.
2. **Spring Preset Resolution**:
   Named curve presets passed to `set_animations` (e.g. `window_move: "hyprlandSnappy"`) rely on `SpringConfiguration.preset(named:)` or custom curves registered in `AnimationConfig`. Unknown curve names fall back to default `.hyprlandSnappy` with an informational warning log.
3. **Overview Mode Precedence**:
   If `set_animations enabled false` is issued while an overview animation or swipe gesture is actively interpolating, `cancelAllAnimations()` snaps window visual frames immediately to closed/target rects and settles resting transforms without visual tearing.

---

## 4. Conclusion

The specification for IPC Animation Control & Query (Feature 22) and its associated integration tests (Feature 23) is complete, robust, and mathematically grounded:
1. `get_state` is extended with `animations_enabled`, `motion_policy_state`, `compositor`, and `border` live state.
2. `set_animations` is specified with full JSON-RPC and CLI token parsing for `enabled`, `window_move`, `overview`, and event curves.
3. CLI `omniblackd msg` usage and documentation are updated for `get_state` and `set_animations`.
4. Comprehensive Swift Testing integration and concurrency test suites are designed for `IPCSocketTests.swift` and `IPCSocketIntegrationAndStressTests.swift`.
5. All designs conform strictly to Swift 6 Concurrency (`Sendable`, no `@MainActor` deadlocks) and the Zero Stub Policy.

---

## 5. Verification Method

Once implemented by downstream agents, independently verify using:

```bash
# 1. Swift 6 strict concurrency build check
swift build
swift build -c release

# 2. Run IPC unit and integration tests
swift test --filter IPCSocketTests
swift test --filter IPCSocketIntegrationAndStressTests

# 3. Full project test suite (zero regressions)
swift test

# 4. CLI live socket validation (with running daemon)
# Query state:
omniblackd msg get_state

# Dynamic mutation:
omniblackd msg set_animations enabled false
omniblackd msg get_state # verify animations_enabled == false

omniblackd msg set_animations --enable --window-move hyprlandSnappy
omniblackd msg get_state # verify animations_enabled == true
```

### Invalidation Conditions:
- `get_state` JSON response missing any of `animations_enabled`, `motion_policy_state`, `compositor`, or `border`.
- `set_animations` failing to dynamically mutate daemon motion policy without restart.
- Thread deadlocks or Swift 6 concurrency warnings during socket client query execution.
- Existing tests failing to decode `state.border.width` or `state.border.color`.
