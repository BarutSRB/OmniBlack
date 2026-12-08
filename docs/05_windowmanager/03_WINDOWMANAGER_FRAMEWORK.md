# WindowManager.framework Swift 6 Interfaces & Protocols

## 1. Overview & Framework Scope

`WindowManager.framework` (`/System/Library/PrivateFrameworks/WindowManager.framework`) is Apple's modern Swift 6 framework governing Stage Manager, Mission Control coordination, native tiling, and gesture-driven workspace interactions.

Unlike the Objective-C foundational layer (`WindowManagement.framework`), `WindowManager.framework` is designed with strict Sendable semantics, actor isolation, and type-safe asynchronous patterns. It acts as the primary client library through which `Dock.app` coordinates high-level UI presentation with the `WindowManager.app` daemon.

---

## 2. Master Client Facade: `WindowManager.WindowManager`

The entry point for window management coordination is the shared singleton `WindowManager.shared`:

```swift
import Foundation
import CoreGraphics
import QuartzCore

public final class WindowManager: @unchecked Sendable {
    public static let shared: WindowManager

    /// Global preferences and configuration settings
    public var preferences: WindowManagerPreferencesController { get }

    // MARK: - Space & Window Assignment

    /// Atomically assigns windows to target spaces using CAFenceHandle synchronization
    public func assignWindows(
        _ windowIDs: [UInt32],
        toSpaces: [UInt64],
        removingFrom options: CGSSpaceListOptions,
        fence: CAFenceHandle?
    ) throws

    /// Adds windows to a single space with asynchronous completion
    public func add(
        _ windowIDs: [UInt32], 
        to spaceID: UInt64, 
        completion: @escaping @Sendable (Bool) -> Void
    )

    // MARK: - Coordinators & Monitors

    /// Creates an Expose/Mission Control coordinator
    public func createExposeCoordinator() -> ExposeCoordinator

    /// Creates a monitor tracking desktop peek / reveal interactions
    public func createDesktopPeekMonitor() -> WindowManagerDesktopPeekMonitor

    /// Creates a monitor tracking Stage Manager vs standard windowing modes
    public func createWindowingModeMonitor() -> WindowManagerWindowingModeMonitor

    /// Creates an interactive draggable overlay session (e.g. Stage Manager drag targets)
    public func createDraggableOverlaySession(
        target: WindowManagerDraggableOverlaySession.Target,
        overlayWindowID: UInt32,
        contentInsets: NSEdgeInsets
    ) -> WindowManagerDraggableOverlaySession

    // MARK: - Assertions & Overrides

    /// Takes an assertion temporarily disabling Exposé
    public func createExposeDisableAssertion() throws -> ExposeDisableAssertion

    /// Takes an assertion temporarily disabling system trackpad gestures
    public func createSystemGestureDisableAssertion() throws -> SystemGestureDisableAssertion

    /// Reveals a modal window above Stage Manager sets
    public func createModalRevealAssertion(
        inclusions: [Inclusion], 
        animated: Bool
    ) throws -> WindowManagerModalRevealAssertion

    /// Reveals desktop widgets above windows
    public func createWidgetRevealAssertion(
        inclusions: [Inclusion], 
        animated: Bool
    ) throws -> WindowManagerWidgetRevealAssertion

    // MARK: - Synchronous IPC Routines

    /// Retrieves the live spatial layout state across all connected displays
    public func synchronouslyRequestLayoutState() throws -> WindowManagerLayoutState

    /// Requests exclusive layout authority over window positioning
    public func synchronouslyRequestLayoutControl() throws -> WindowManagerLayoutControl

    /// Synchronously creates a new managed virtual desktop space on the specified display
    public func synchronouslyRequestCreateManagedSpace(displayUUID: String?) throws -> UInt64

    /// Synchronously destroys an existing virtual space
    public func synchronouslyRequestDestroySpace(_ spaceID: UInt64) throws

    /// Requests a transition coordinator for remote space or stage swaps
    public func synchronouslyRequestRemoteTransitionCoordinator(
        ofType type: WindowManagerRemoteTransitionCoordinator.TransitionType
    ) throws -> WindowManagerRemoteTransitionCoordinator

    /// Flushes and commits all pending geometry mutations to WindowServer
    public func synchronouslyCommitPendingUpdates()

    /// Gathers diagnostic telemetry and active stage hierarchies
    public func synchronouslyDiagnose() throws -> Data
}
```

---

## 3. Server Wire Protocol: `AgentXPCProxyServerInterface` (53 Methods)

`AgentXPCProxyServerInterface` is the authoritative protocol exported by `WindowManager.app` on `com.apple.windowmanager.server`. Recovered via binary disassembly of `WindowManager.AdminXPCConnection`:

```objc
@protocol AgentXPCProxyServerInterface

// Window Activation & Spatial Movement
- (void)xpcActivateWindowWithWindow:(uint32_t)wid 
                         completion:(void (^)(BOOL success))completion;

- (void)xpcAddWindowsToSpaceWithWindowIDs:(NSArray<NSNumber *> *)wids 
                                  spaceID:(uint64_t)spaceID 
                               completion:(void (^)(BOOL success))completion;

- (void)xpcAssignWindows:(NSArray<NSNumber *> *)wids 
                toSpaces:(NSArray<NSNumber *> *)spaces 
            removingFrom:(uint32_t)flags 
                   fence:(id)fence 
              completion:(void (^)(BOOL success))completion;

// Desktop Peek & Reveal
- (void)xpcBeginDesktopPeekMonitor:(id)monitorID 
                        completion:(void (^)(BOOL success))completion;

- (void)xpcEndDesktopPeekMonitor:(id)monitorID 
                      completion:(void (^)(BOOL success))completion;

- (void)xpcRevealWindowFromShowDesktop:(id)token 
                              windowID:(uint32_t)wid 
                            completion:(void (^)(BOOL success))completion;

// Draggable Overlay Sessions
- (void)xpcBeginDraggableOverlaySession:(id)sessionID 
                                 target:(id)target 
                        overlayWindowID:(uint32_t)wid 
                          contentInsets:(NSEdgeInsets)insets 
                             completion:(void (^)(BOOL success))completion;

- (void)xpcEndDraggableOverlaySession:(id)sessionID 
                           completion:(void (^)(BOOL success))completion;

- (void)xpcGetExpectedFrameForTarget:(id)target 
                          overlaySize:(CGSize)size 
                        contentInsets:(NSEdgeInsets)insets 
                           completion:(void (^)(CGRect frame))completion;

// Expose & Mission Control Coordination
- (void)xpcBeginExposeCoordinator:(id)coordID 
                       completion:(void (^)(BOOL success))completion;

- (void)xpcEndExposeCoordinator:(id)coordID 
                     completion:(void (^)(BOOL success))completion;

- (void)xpcExposeCoordinator:(id)coordID 
            toggleExposeMode:(id)mode 
                  transition:(id)transition 
                  completion:(void (^)(BOOL success))completion;

- (void)xpcExposeCoordinator:(id)coordID 
            toggleExposeMode:(id)mode 
                  transition:(id)transition 
                     shownBy:(id)shownBy 
                  completion:(void (^)(BOOL success))completion;

- (void)xpcSetSpaceChangeDeltasEnabledWithExposeCoordinator:(id)coordID 
                                                    enabled:(BOOL)enabled 
                                                 completion:(void (^)(BOOL success))completion;

// Window Picking Modes
- (void)xpcBeginWindowPickingModeWithSelectedWindow:(uint32_t)wid 
                                         completion:(void (^)(BOOL success))completion;

- (void)xpcEndWindowPickingModeWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcBeginWindowPickingSessionWithConfiguration:(id)config 
                                           completion:(void (^)(BOOL success))completion;

- (void)xpcEndWindowPickingSessionWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcHighlightWindowForPicking:(uint32_t)wid 
                          completion:(void (^)(BOOL success))completion;

- (void)xpcGetCurrentWindowPickingOrderedWindowsPerSpaceWithCompletion:(void (^)(NSDictionary *windows))completion;

- (void)xpcUpdateWindowPickingSessionClientInfo:(id)info 
                                     completion:(void (^)(BOOL success))completion;

// Windowing Mode & Stage Manager
- (void)xpcBeginWindowingModeMonitor:(id)monitorID 
                          completion:(void (^)(BOOL success))completion;

- (void)xpcEndWindowingModeMonitor:(id)monitorID 
                        completion:(void (^)(BOOL success))completion;

- (void)xpcSetStageManagerEnabled:(BOOL)enabled 
                       completion:(void (^)(BOOL success))completion;

// Remote Transitions & Space Swaps
- (void)xpcRequestRemoteTransitionCoordinationWithTransitionType:(id)type 
                                                      completion:(void (^)(BOOL success))completion;

- (void)xpcInitializeRemoteTransitionInWithFinalLayoutState:(id)state 
                                          windowAnimations:(id)wAnims 
                                         displayAnimations:(id)dAnims 
                                                   options:(uint8_t)opts 
                                                startingAt:(double)timestamp 
                                                completion:(void (^)(BOOL success))completion;

- (void)xpcInitializeRemoteTransitionCoordinationOutWithInitialLayoutState:(id)state 
                                                         windowAnimations:(id)wAnims 
                                                        displayAnimations:(id)dAnims 
                                                                  options:(uint8_t)opts 
                                                               startingAt:(double)timestamp 
                                                               completion:(void (^)(BOOL success))completion;

- (void)xpcUpdateRemoteTransitionInTo:(double)progress 
                           completion:(void (^)(BOOL success))completion;

- (void)xpcUpdateRemoteTransitionOutTo:(double)progress 
                            completion:(void (^)(BOOL success))completion;

- (void)xpcFinalizeRemoteTransitionInCompletion:(void (^)(BOOL success))completion;

- (void)xpcFinalizeRemoteTransitionOutWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcCancelRemoteTransitionInCompletion:(void (^)(BOOL success))completion;

- (void)xpcCancelRemoteTransitionOutWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcReleaseRemoteTransitionCoordinationWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcPerformWindowSwapFadeFromWindow:(uint32_t)fromWID 
                                  toWindow:(uint32_t)toWID 
                               frameSpring:(id)fSpring 
                               alphaSpring:(id)aSpring 
                                completion:(void (^)(BOOL success))completion;

// Space Management
- (void)xpcCreateManagedSpaceWithDisplayUUID:(NSString *)displayUUID 
                                  completion:(void (^)(uint64_t spaceID))completion;

- (void)xpcDestroySpaceWithSpace:(uint64_t)spaceID 
                      completion:(void (^)(BOOL success))completion;

- (void)xpcProvideVisibilityHintForSpace:(uint64_t)spaceID 
                              completion:(void (^)(BOOL success))completion;

- (void)xpcUpdateFullscreenSpaceNames:(id)names 
                           completion:(void (^)(BOOL success))completion;

// Layout Control & Invalidation
- (void)xpcRequestLayoutControlWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcReleaseLayoutControlWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcRequestLayoutStateWithCompletion:(void (^)(id layoutState))completion;

- (void)xpcCommitPendingUpdatesWithCompletion:(void (^)(BOOL success))completion;

- (void)xpcDiagnose:(void (^)(NSDictionary *diagnosticInfo))completion;

// Assertions
- (void)xpcTakeExposeDisableAssertion:(id)assertionID 
                           completion:(void (^)(BOOL success))completion;

- (void)xpcReleaseExposeDisableAssertion:(id)assertionID 
                             completion:(void (^)(BOOL success))completion;

- (void)xpcTakeSystemGestureDisableAssertion:(id)assertionID 
                                  completion:(void (^)(BOOL success))completion;

- (void)xpcReleaseSystemGestureDisableAssertion:(id)assertionID 
                                     completion:(void (^)(BOOL success))completion;

- (void)xpcTakeModalRevealAssertion:(id)assertionID 
                     withInclusions:(id)inclusions 
                           animated:(BOOL)animated 
                         completion:(void (^)(BOOL success))completion;

- (void)xpcReleaseModalRevealAssertion:(id)assertionID 
                             completion:(void (^)(BOOL success))completion;

// Dock & Shell Coordination
- (void)xpcSetDockInfo:(uint32_t)displayID 
          currentInset:(double)cInset 
          maximumInset:(double)mInset 
           orientation:(uint32_t)orientation 
            completion:(void (^)(BOOL success))completion;

// Native Window Tiling (macOS 15)
- (void)xpcTileWindow:(id)request 
           completion:(void (^)(BOOL success))completion;

@end
```

---

## 4. Client Callback Interface: `AgentXPCProxyClientInterface` (12 Callbacks)

Exported by `Dock.app` to receive real-time push notifications from `WindowManager.app`:

```objc
@protocol AgentXPCProxyClientInterface

/// Notifies that one or more active assertions were forcibly revoked or timed out
- (void)assertionsDidCancelWithIDs:(NSArray<id> *)ids;

/// Queries the client for current Dock window IDs to preserve z-order exclusions
- (void)currentDockWindowIDs:(void (^)(NSArray<NSNumber *> *windowIDs))reply;

/// Notifies that the desktop peek monitor state transitioned (resting, peeking, revealed)
- (void)desktopPeekMonitorStateDidChange:(id)state;

/// Notifies that window picking session was cancelled by user
- (void)didCancelWindowPickingMode;

/// Notifies that window picking completed with a selected window target
- (void)didEndWindowPickingModeWithSelectedWindow:(uint32_t)wid;

/// Notifies that the target window of an active draggable overlay closed
- (void)draggableOverlaySessionTargetDidClose:(id)target;

/// Notifies that Exposé mode transitioned (e.g. entering All Windows, App Exposé, or None)
- (void)exposeModeDidChange:(id)mode;

/// Notifies of dynamic change in the minimum reveal padding required for Dock icons
- (void)minimumDockRevealAmountDidChange:(double)amount;

/// Notifies of virtual space membership or frame changes across displays
- (void)spacesDidChange:(NSArray<id> *)spaces;

/// Notifies that virtual space display order was rearranged
- (void)spacesDidChangeOrder;

/// Notifies that the ordered window list within a picking session updated
- (void)windowPickingSessionDidUpdateWithOrderedWindows:(NSArray<id> *)windows;

/// Notifies that the windowing mode changed (e.g. Stage Manager enabled/disabled)
- (void)windowingModeStateDidChange:(id)state;

@end
```

---

## 5. Mission Control: `ExposeCoordinator` & `ExposeCoordinatorDelegate`

`ExposeCoordinator` bridges Stage Manager with Mission Control:

```swift
public protocol ExposeCoordinatorDelegate: AnyObject {
    /// Informs coordinator of window IDs owned by Dock that must not be scaled
    func currentDockWindowIDs() -> [UInt32]

    /// Receives fine-grained spatial deltas when spaces are modified
    func spacesDidChange(deltas: [SpaceChangeDelta])

    /// Receives notifications when user triggers Mission Control or App Exposé
    func exposeModeDidChange(_ mode: WindowManagerExposeMode)

    /// Informs delegate when spaces bar order changes
    func spacesDidChangeOrder()

    /// Informs delegate when Dock reveal amount is modulated
    func minimumDockRevealAmountDidChange(_ amount: Double)
}

public final class ExposeCoordinator: @unchecked Sendable {
    public weak var delegate: ExposeCoordinatorDelegate?

    public func setSpaceChangeDeltasEnabled(_ enabled: Bool)
    public func toggleExposeMode(_ mode: WindowManagerExposeMode, transition: WindowManagerTransition)
    public func invalidate()
}
```

---

## 6. Multi-Touch Input: `SystemGestureManager`

`SystemGestureManager` binds low-level multi-touch HID stream events to WindowServer `SLSTransaction` animations:

```swift
public final class SystemGestureManager {
    public init(
        transaction: SLSTransactionRef, 
        cid: UInt32, 
        registry: Gestures.ClientGestureRegistry, 
        timeScheduler: Gestures.TimeScheduler?
    )

    /// Configures active gesture recognizers within an atomic transaction
    public func updateGestures(
        transaction: SLSTransactionRef, 
        configurations: [SystemGestureConfiguration]
    ) throws

    /// Updates global gesture parameters (pinch thresholds, swipe resistance)
    public func updateGlobalGestureConfiguration(
        configurations: [SystemGestureGlobalConfiguration]
    ) throws

    /// Ingests raw CGEvent records from the private gesture tap
    public func handleEvent(_ event: CGEvent)

    /// Invalidates and unbinds all gesture recognizers
    public func invalidate(transaction: SLSTransactionRef)
}
```

### 6.1 Supported System Gesture Recognizers

| Recognizer Class | Gesture Trigger | Action Performed |
|---|---|---|
| `CampoSystemGesture` | Edge trackpad swipe | Invokes Stage Manager strip presentation |
| `StageManagerStripSystemGesture` | Edge scrub / pressure | Dynamically reveals or hides inactive stage strip |
| `SpaceSwapSystemGesture` | 3-finger / 4-finger horizontal swipe | Triggers interactive fluid space transition |
| `AppExposeAppSwapSystemGesture` | 2-finger horizontal swipe in App Exposé | Cycles between applications in Exposé mode |
| `ShowDesktopSystemGesture` | 4-finger thumb pinch outward | Dismisses all stages off-screen to reveal desktop |

### 6.2 Low-Level Gesture Event Decoding (Type 29, Subtype 32)
`SystemGestureManager` ingests raw gesture records dispatched by WindowServer:
- **Event Type Check** (`+0x08`): Must match `29` (`0x1d` = `kCGEventGesture`).
- **Event Subtype Check** (`+0x88`): Must match `32` (`0x20` = Stage Manager Gesture).
- **Transition Progress** (`+0xa4`): IEEE-754 32-bit float ($0.0 \dots 1.0$) decoded via `_SLSEventRecordGetTransitionProgress`.
- **Stage Pressure** (`+0xa8`): IEEE-754 32-bit float ($0.0 \dots 1.0$) decoded via `_SLSEventRecordGetStagePressure`.

When `StageManagerStripSystemGesture` receives pressure events:
1. Pressure linearly modulates strip edge reveal: $X_{\text{strip}} = -W_{\text{strip}} \cdot (1.0 - P)$.
2. If $P \ge \mathbf{0.55}$ upon touch lift, the gesture commits to full strip visibility (`Idle`).
3. If $P < \mathbf{0.55}$, the strip tucks back off-screen via `StageManagerAutoHideTransitionModifier`.

---

## 7. Fluid Motion Dynamics: `WindowManagerSpringBehavior` & Preferences

Apple's fluid motion dynamics in `WindowManager.framework` are governed by `WindowManagerSpringBehavior` and `WindowManagerPreferences`:

```swift
public struct WindowManagerSpringBehavior: Sendable {
    /// Natural period for translation and bounds scaling (0.380s = 380ms)
    public static var defaultPositionResponse: Double { get }
    
    /// Natural period for alpha and fade blending (0.300s = 300ms)
    public static var defaultAlphaResponse: Double { get }
    
    /// Damping ratio (1.000 = Critically Damped, zero overshoot)
    public static var defaultDampingRatio: Double { get }
    
    /// Resting starting velocity (0.0 pt/s)
    public static var defaultInitialVelocity: Double { get }
}

public struct WindowManagerPreferences: Sendable {
    /// Spatial resting cutoff (1.0 pt)
    public static var defaultGeometricEpsilon: Double { get }
    
    /// Generic scalar resting threshold (0.001)
    public static var defaultScalarEpsilon: Double { get }
    
    /// Angular orientation cutoff (0.001 rad)
    public static var defaultRotationEpsilon: Double { get }
    
    /// Color channel convergence cutoff (0.010)
    public static var defaultColorEpsilon: Double { get }
    
    /// Transition progress cutoff (0.010)
    public static var defaultProgressEpsilon: Double { get }
}
```

### 7.1 Empirical Constants Summary

| Property | Swift Mangled Symbol | Ground-Truth Value | Description |
|---|---|---|---|
| `defaultPositionResponse` | `_$s13WindowManager0aB14SpringBehaviorV23defaultPositionResponseSdvgZ` | $\mathbf{0.380\,\text{s}}$ | Translates to $k \approx 273.40\,\text{N/m}$, $c \approx 33.07\,\text{N}\cdot\text{s/m}$. |
| `defaultAlphaResponse` | `_$s13WindowManager0aB14SpringBehaviorV20defaultAlphaResponseSdvgZ` | $\mathbf{0.300\,\text{s}}$ | Translates to $k \approx 438.65\,\text{N/m}$, $c \approx 41.89\,\text{N}\cdot\text{s/m}$. |
| `defaultDampingRatio` | `_$s13WindowManager0aB14SpringBehaviorV19defaultDampingRatioSdvgZ` | $\mathbf{1.000}$ | Critical damping ($\zeta = 1.0$): monotonic decay with no bounce. |
| `defaultInitialVelocity` | `_$s13WindowManager0aB14SpringBehaviorV22defaultInitialVelocitySdvgZ` | $\mathbf{0.000}$ | Initial resting velocity for un-interrupted animations. |
| `defaultGeometricEpsilon` | `_$s13WindowManager0aB11PreferencesV23defaultGeometricEpsilonSdvgZ` | $\mathbf{1.000\,\text{pt}}$ | Motion declares resting when $|x(t) - x_{\text{target}}| < 1.0\,\text{pt}$. |
| `defaultScalarEpsilon` | `_$s13WindowManager0aB11PreferencesV20defaultScalarEpsilonSdvgZ` | $\mathbf{0.001}$ | Dimensionless scalar convergence threshold. |
| `defaultRotationEpsilon` | `_$s13WindowManager0aB11PreferencesV22defaultRotationEpsilonSdvgZ` | $\mathbf{0.001\,\text{rad}}$ | 3D pile skew angular convergence cutoff. |

