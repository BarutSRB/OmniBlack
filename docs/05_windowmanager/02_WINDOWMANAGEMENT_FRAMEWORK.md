# WindowManagement.framework Transactional Wire Models & Specifications

## 1. Overview & Framework Scope

`WindowManagement.framework` (`/System/Library/PrivateFrameworks/WindowManagement.framework`) is the foundational Objective-C and C framework that defines the transactional wire models, data structures, and protocol contracts governing macOS window management.

While `WindowManager.framework` provides higher-level Swift 6 coordination, `WindowManagement.framework` implements the underlying serialization, snapshotting, and atomic action dispatch models consumed by `WindowManager.app`, `Dock.app`, and client processes.

---

## 2. Spatial Staging Model: `WMStage`

`WMStage` models the physical layout region allocated on a given display for window presentation:

```objc
@interface WMStage : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly) CGRect safeArea;
@property (nonatomic, readonly) NSUInteger style;

- (instancetype)initWithFrame:(CGRect)frame style:(NSUInteger)style;
- (instancetype)initWithFrame:(CGRect)frame safeArea:(CGRect)safeArea style:(NSUInteger)style;

+ (BOOL)supportsSecureCoding;

@end
```

### 2.1 Stage Style Enumeration

| Constant Value | Enumeration Name | Description |
|---|---|---|
| `0` | `WMStageStyleDefault` | The primary on-stage workspace where active application windows reside. |
| `1` | `WMStageStyleLeftStrip` | The left-hand thumbnail strip where inactive stage piles are parked. |
| `2` | `WMStageStyleRightStrip` | The right-hand thumbnail strip (used when the Dock is pinned to the left edge). |

---

## 3. Window Model & Snapshotting: `_WMWindow` & `WMWindowPropertySnapshot`

WindowServer and WindowManager track client window state through immutable snapshots represented by `WMWindowPropertySnapshot`. Every snapshot maintains a 64-bit property validity bitmask (`_validProperties`) indicating which window attributes are present or mutated.

### 3.1 Exhaustive 21-Bit Property Mask Table

Disassembled from `-[WMWindowPropertySnapshot propertiesByMergingProperties:]`:

| Bit Index | Hex Mask | Property Name | Type / Field | Semantic Description |
|---|---|---|---|---|
| **0** | `0x00000001` | **Frame** | `CGRect _frame` | Primary presentation frame in global display coordinates. |
| **1** | `0x00000002` | **Window Level** | `int32_t _windowLevel` | Server z-order tier (`kCGNormalWindowLevel`, `kCGFloatingWindowLevel`, etc.). |
| **3** | `0x00000008` | **Title** | `NSString *_title` | Window title string displayed in Exposé and menus. |
| **4** | `0x00000010` | **Persistent Identifier** | `NSString *_persistentIdentifier` | App-agnostic persistent window ID surviving restarts. |
| **6** | `0x00000040` | **Type Identifier** | `NSString *_typeIdentifier` | Window role UTI / identifier (e.g. document, utility, panel). |
| **7** | `0x00000080` | **Type** | `uint64_t _type` | Window classification bitmask. |
| **9** | `0x00000200` | **Presentation Mode** | `uint64_t _presentationMode` | 0 = Normal, 1 = Fullscreen, 2 = Stage Mode. |
| **12** | `0x00001000` | **Desktop Icon Rects** | `NSArray<WMWindowDesktopIconRectInfo*> *` | Array of bounding boxes for desktop icons occluded by window. |
| **13** | `0x00002000` | **Shadow Properties** | `_WMWindowShadowProperties *` | Active/inactive window shadow metrics and blur densities. |
| **14** | `0x00004000` | **Corner Radius** | `double _cornerRadius` | Continuous window corner rounding radius. |
| **15** | `0x00008000` | **Child Window Infos** | `NSArray<WMWindowChildInfo*> *` | Modal sheets, drawer panels, and popovers bound to window. |
| **18** | `0x00040000` | **Tags** | `NSSet<NSNumber*> *_tags` | Server window tags (`kCGSWindowTag*`). |
| **20** | `0x00100000` | **Style Mask** | `uint64_t _styleMask` | AppKit / CGS window style mask bits. |
| **22** | `0x00400000` | **Explicit Collection Behavior**| `uint64_t _explicitCollectionBehavior` | Developer-assigned `NSWindowCollectionBehavior` flags. |
| **23** | `0x00800000` | **Implicit Collection Behavior**| `uint64_t _implicitCollectionBehavior` | WindowServer-inferred collection behaviors. |
| **25** | `0x02000000` | **Unmanaged Frame** | `CGRect _unmanagedFrame` | Nominal user-positioned frame when not tiled or staged. |
| **26** | `0x04000000` | **Display Change Seed** | `uint64_t _displayChangeSeed` | Monotonic display epoch seed for display reconfiguration. |
| **27** | `0x08000000` | **Frame Event Time** | `uint64_t _frameEventTime` | Timestamp of last user-initiated window geometry modification. |
| **29** | `0x20000000` | **Stub PSN** | `CPSProcessSerNum _stubProcessSerialNumber` | Process serial number owning the client window. |
| **30** | `0x40000000` | **Bottom Margin** | `double _bottomMargin` | Safe area bottom offset (Dock or notch clearance). |

---

## 4. Transactional Wire Actions: `WMWindowTransactionAction`

All window management operations are modeled as atomic transaction actions dispatched via `WMWindowTransaction`. Live binary disassembly and runtime introspection recovered the complete catalog of **all 31 discrete transaction actions**:

```objc
@interface WMWindowTransactionAction : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) NSInteger actionType;
@property (nonatomic, readonly) NSArray *fences;
@end
```

### 4.1 Exhaustive 31-Action Table

| Action ID | Action Name | Class / Factory Method | Wire Payload Object / Struct | Description |
|---|---|---|---|---|
| **1** | `CreateWindow` | `+actionForCreatingWindow:fences:` | `_WMWindow*`, fences | Registers a new client window in WindowManager state. |
| **2** | `UpdateWindow` | `+actionForUpdatingWindow:updatedProperties:fences:` | `_WMWindow*`, `validPropertiesMask: u64`, fences | Updates specific properties indicated by property bitmask. |
| **3** | `DestroyWindow` | `+actionForDestroyingWindow:fences:` | `_WMWindow*`, fences | Removes a client window from all spaces, stages, and tiles. |
| **4** | `OrderWindow` | `+actionForOrderingWindowWithInfo:fences:` | `_WMWindowOrderingInfo*` | Changes relative z-order: above, below, or out. |
| **5** | `MiniaturizeWindows` | `+actionForMiniaturizingWindows:fences:` | `NSArray<NSString*>*` windowIDs | Collapses windows into Dock miniaturized state. |
| **6** | `DeminiaturizeWindows` | `+actionForDeminiaturizingWindows:fences:` | `NSArray<NSString*>*` windowIDs | Restores miniaturized windows to normal on-screen state. |
| **7** | `HideApplication` | `+actionForHidingApplicationWithFences:` | fences | Orders all windows of target application off-screen. |
| **8** | `UnhideApplication` | `+actionForUnhidingApplicationWithFences:` | fences | Restores hidden application windows to their prior spaces. |
| **9** | `StartLoginTransition` | `+actionForStartingLoginTransitionWithFences:` | fences | Initiates window presentation fade-in during login. |
| **10** | `FinishLoginTransition`| `+actionForFinishingLoginTransitionWithFences:` | fences | Finalizes login display presentation and enables input taps. |
| **11** | `CycleWindowsForward` | `+actionForCyclingWindowsForwardWithFences:` | fences | Cycles focus forward within the active application set. |
| **12** | `CycleWindowsBackward`| `+actionForCyclingWindowsBackwardWithFences:` | fences | Cycles focus backward within the active application set. |
| **13** | `ReplaceWindowSetWindow`| `+actionForReplacingWindowSetWindowWithInfo:fences:`| `_WMReplaceWindowSetWindowActionInfo*` | Swaps an existing window in a stage pile with a new window. |
| **14** | `FinishRestoration` | `+actionForFinishingRestorationWithFences:` | fences | Signals completion of saved state window restoration. |
| **15** | `BeginTermination` | `+actionForBeginningTerminationWithFences:` | fences | Pre-clears window animations prior to application quit. |
| **16** | `CancelTermination` | `+actionForCancellingTerminationWithFences:` | fences | Re-orders windows back on screen if quit was cancelled. |
| **17** | `WillEnterFullscreen` | `+actionForWillEnterFullscreen:fences:` | fences | Pre-allocates fullscreen space and suppresses menubar. |
| **18** | `DidEnterFullscreen` | `+actionForDidEnterFullscreen:fences:` | fences | Transitions window to native fullscreen presentation. |
| **19** | `WillExitFullscreen` | `+actionForWillExitFullscreen:toSpace:fences:` | `spaceID: u64`, fences | Prepares window return from fullscreen to user space. |
| **20** | `DidExitFullscreen` | `+actionForDidExitFullscreen:toSpace:fences:` | `spaceID: u64`, fences | Completes exit transition and restores normal space layout. |
| **21** | `OrderAllWindowsFront`| `+actionForOrderingAllWindowsFrontWithInfo:fences:` | `_WMOrderAllWindowsFrontActionInfo*` | Brings all application windows to the front of the display. |
| **22** | `ProposeKeyWindow` | `+actionForProposingKeyWindowWithInfo:fences:` | `_WMProposeKeyWindowActionInfo*` | Proposes key window focus change to WindowManager. |
| **23** | `ProposeMainWindow` | `+actionForProposingMainWindowWithInfo:fences:` | `_WMProposeKeyWindowActionInfo*` | Proposes main window focus change to WindowManager. |
| **24** | `RemoveWindowFromUserSet`| `+actionForRemoveWindowFromUserSetActionInfo:fences:`| `_WMRemoveWindowFromUserSetActionInfo*`| Removes window from custom user grouping. |
| **25** | `AssignToSpaces` | `+actionForAssignToSpacesActionInfo:fences:` | `_WMAssignToSpacesActionInfo*` | Assigns window to one or more virtual spaces. |
| **26** | `ClearDisplayAffinity` | `+actionForClearDisplayAffinityForWindows:fences:` | `NSArray<NSString*>*` windowIDs | Removes display binding, allowing window to follow active space. |
| **27** | `RequestTilingPosition`| `+actionForRequestTilingPositionActionInfo:fences:`| `_WMRequestTilingPositionActionInfo*` | Requests native tiling arrangement (macOS 15). |
| **28** | `RestoreTilingState` | `+actionForRestoreTilingStateActionInfo:fences:` | `_WMRestoreTilingStateActionInfo*` | Restores pre-tiled window frame and properties. |
| **29** | `ClientResizeResponse` | `+actionForClientResizeWindowResponseActionInfo:fences:` | `_WMClientResizeWindowResponseActionInfo*` | Client ACK confirming window redraw at requested size. |
| **30** | `WindowProcessedDisplayReconfig` | `+actionForWindowProcessedDisplayReconfigActionInfo:fences:` | `_WMWindowProcessedDisplayReconfigActionInfo*` | Client ACK confirming layout on new display seed. |
| **31** | `ResetSpacesForWindows`| `+actionForResetSpacesForWindows:fences:` | `NSArray<NSString*>*` windowIDs | Resets spaces assignment back to primary current space. |

---

## 5. Motion Physics: `_WMSpringAnimationSettings`

Stage transitions, window minimization, and native tiling animations use spring dynamics rather than linear or cubic-bezier easing curves.

```objc
@interface _WMSpringAnimationSettings : NSObject <NSCopying, NSMutableCopying, NSSecureCoding>

@property (nonatomic, readonly) double mass;
@property (nonatomic, readonly) double stiffness;
@property (nonatomic, readonly) double damping;
@property (nonatomic, readonly) double epsilon;
@property (nonatomic, readonly) double initialVelocity;

- (instancetype)initWithMass:(double)mass 
                   stiffness:(double)stiffness 
                     damping:(double)damping 
                     epsilon:(double)epsilon 
             initialVelocity:(double)initialVelocity;

+ (BOOL)supportsSecureCoding;

@end
```

### 5.1 Physical Spring Equations & Empirical Parameters
The physical behavior follows a damped harmonic oscillator:
$$m \frac{d^2x}{dt^2} + c \frac{dx}{dt} + k x = 0$$

Where ground-truth values recovered from `WindowManager.framework` (`WindowManagerSpringBehavior` and `WindowManagerPreferences`) define:
- Mass ($m$): $1.0$ (normalized)
- **Position Response ($T_{\text{pos}}$)**: $\mathbf{0.380\,\text{s}}$ ($380\,\text{ms}$)
  - Natural angular frequency: $\omega_n = \frac{2\pi}{T_{\text{pos}}} = \frac{2\pi}{0.380} \approx 16.5347\,\text{rad/s}$
  - Stiffness ($k_{\text{pos}}$): $m \cdot \omega_n^2 \approx \mathbf{273.40\,\text{N/m}}$
  - Damping ($c_{\text{pos}}$): $2\zeta\sqrt{k \cdot m} \approx \mathbf{33.07\,\text{N}\cdot\text{s/m}}$
- **Alpha Response ($T_{\text{alpha}}$)**: $\mathbf{0.300\,\text{s}}$ ($300\,\text{ms}$)
  - $\omega_{n,\text{alpha}} = \frac{2\pi}{0.300} \approx 20.944\,\text{rad/s}$
  - $k_{\text{alpha}} \approx \mathbf{438.65\,\text{N/m}}$
  - $c_{\text{alpha}} \approx \mathbf{41.89\,\text{N}\cdot\text{s/m}}$
- **Damping Ratio ($\zeta$)**: $\mathbf{1.000}$ (**Critically damped**, guaranteeing complete absence of overshoot or oscillations)
- **Initial Velocity ($v_0$)**: $0.0\,\text{pt/s}$ (with dynamic velocity handoff for in-flight redirections)
- **Resting Epsilons**:
  - Geometric: $\epsilon_{\text{geom}} = \mathbf{1.0\,\text{pt}}$
  - Scalar: $\epsilon_{\text{scalar}} = \mathbf{0.001}$
  - Rotation: $\epsilon_{\text{rot}} = \mathbf{0.001\,\text{rad}}$

---

## 6. Window Rim & Shadow Physics: `_WMWindowShadowProperties`

Disassembly of `_WMWindowShadowProperties` from `WindowManagement.framework` refutes simplified elevation models and establishes Apple's ground-truth 20-property multi-tier inner/outer rim and drop shadow model:

```objc
@interface _WMWindowShadowProperties : NSObject <NSCopying, NSSecureCoding>

// Active Window (On-Stage Canvas) Parameters
@property (nonatomic) float activeRadius;                 // Default: 28.0f (pt blur spread)
@property (nonatomic) float activeDensity;                // Default: 0.35f (outer shadow alpha)
@property (nonatomic) float activeVerticalOffset;         // Default: 12.0f (pt vertical drop)
@property (nonatomic, getter=hasActiveHardRimStyle) BOOL activeHardRimStyle; // Default: YES
@property (nonatomic) float activeRimDensity;             // Default: 0.15f (outer 1pt rim alpha)
@property (nonatomic) float activeRimRadius;              // Default: 1.0f  (outer rim thickness)
@property (nonatomic, getter=isActiveRimWhite) BOOL activeRimWhite;          // Default: YES (white highlight)
@property (nonatomic) float activeInnerRimDensity;        // Default: 0.20f (inner rim alpha)
@property (nonatomic) float activeInnerRimRadius;         // Default: 0.5f  (inner rim thickness)
@property (nonatomic, getter=isActiveInnerRimWhite) BOOL activeInnerRimWhite;// Default: YES

// Inactive Window (Strip Pile Thumbnail) Parameters
@property (nonatomic) float inactiveRadius;               // Default: 10.0f (compressed blur)
@property (nonatomic) float inactiveDensity;              // Default: 0.18f (attenuated alpha)
@property (nonatomic) float inactiveVerticalOffset;       // Default: 4.0f  (compressed drop)
@property (nonatomic, getter=hasInactiveHardRimStyle) BOOL inactiveHardRimStyle; // Default: YES
@property (nonatomic) float inactiveRimDensity;           // Default: 0.08f
@property (nonatomic) float inactiveRimRadius;            // Default: 0.5f
@property (nonatomic, getter=isInactiveRimWhite) BOOL inactiveRimWhite;          // Default: YES
@property (nonatomic) float inactiveInnerRimDensity;      // Default: 0.10f
@property (nonatomic) float inactiveInnerRimRadius;       // Default: 0.25f
@property (nonatomic, getter=isInactiveInnerRimWhite) BOOL inactiveInnerRimWhite;// Default: YES

+ (BOOL)supportsSecureCoding;

@end
```

### 6.1 Stage-to-Strip Shadow Transition
When a window transitions from the active stage into an inactive strip pile:
1. Outer blur radius contracts from $28.0\,\text{pt}$ to $10.0\,\text{pt}$.
2. Vertical drop shadow offset compresses from $12.0\,\text{pt}$ to $4.0\,\text{pt}$.
3. Shadow density is attenuated by multiplier $\kappa_{\text{shadow}} = 0.52$ ($0.35 \times 0.52 \approx 0.18$).
4. Rim highlight thickness and density contract to prevent high-frequency aliasing on scaled thumbnails ($0.16 \le S \le 0.24$).

---

## 7. Wire Protocols: `WMXPCServerInterface` & `WMXPCClientInterface`

### 7.1 `WMXPCServerInterface` (Client -> WindowManager.app)
```objc
@protocol WMXPCServerInterface

- (void)handleXPCWindowTransaction:(WMXPCWindowTransaction *)transaction 
                 completionHandler:(void (^)(BOOL success, NSError *error))completionHandler;

- (void)retrieveStagesWithReply:(void (^)(NSArray<WMStage *> *stages, NSError *error))reply;

- (void)proposeKeyWindowWithInfo:(_WMProposeKeyWindowActionInfo *)info 
                           reply:(void (^)(BOOL granted, NSError *error))reply;

- (void)proposeMainWindowWithInfo:(_WMProposeKeyWindowActionInfo *)info 
                            reply:(void (^)(BOOL granted, NSError *error))reply;

- (void)notifyClickDidEndOnDesktopBackgroundWindow:(NSString *)windowID;

- (void)performAsynchronousBridgedWindowManagementOperation:(id)operation;

- (void)performSynchronousBridgedWindowManagementOperation:(id)operation 
                                             replyHandler:(void (^)(id result, NSError *error))replyHandler;

@end
```

### 7.2 `WMXPCClientInterface` (WindowManager.app -> Client)
```objc
@protocol WMXPCClientInterface

- (void)updateStages:(NSArray<WMStage *> *)stages 
   displayChangeSeed:(NSNumber *)displayChangeSeed;

- (void)applyAgentPropertySnapshots:(NSArray<WMWindowAgentPropertySnapshot *> *)snapshots;

- (void)performResizeWindowRequest:(_WMClientResizeWindowRequest *)request;

- (void)performFullscreenTileRequest:(_WMClientFullscreenTileRequest *)request 
                               reply:(void (^)(_WMClientFullscreenTileResponse *))reply;

- (void)performFullscreenExitRequest:(_WMClientFullscreenExitRequest *)request 
                               reply:(void (^)(_WMClientFullscreenExitResponse *))reply;

- (void)handleRestoreTilingStateActionResponse:(_WMRestoreTilingStateActionResponse *)response;

- (void)makeKeyWindowWithWindowIdentifier:(NSString *)windowID;

- (void)resignKeyWindowWithWindowIdentifier:(NSString *)windowID;

- (void)proposeKeyAndMainApplicationResponse:(NSString *)keyWindow 
                                  mainWindow:(NSString *)mainWindow;

- (void)hideApplicationResponse:(NSString *)bundleID;

- (void)unhideApplicationResponse:(NSString *)bundleID;

- (void)windowMiniaturizationResponse:(NSString *)windowID;

- (void)windowDeminiaturizationResponse:(NSString *)windowID;

@end
```
