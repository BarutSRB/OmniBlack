# OmniBlack → True Hyprland/niri on macOS 27.2: Master Component Report

*Synthesizer output. Environment: macOS 27.2 (26B5091g), arm64e, SIP disabled + AMFI relaxed. Inputs: 12 adversarially-verified domain maps + 3 WindowServer-scope lenses. All symbol claims below reflect the verifiers' `dyld_info -exports` reality-checks against the live shared cache; speculative/wrong-named symbols are flagged and downgraded.*

---

## 1. Executive Answer

**No WindowServer rewrite is required — not the whole daemon, and not "some frameworks of it" in the sense of shipping a replacement server.** WindowServer/SkyLight already owns every pixel-compositing, display, input-transport, and session behavior that Hyprland/niri build from scratch on DRM/KMS/libinput; OmniBlack reaches all of it as a *privileged client* through the restricted Universal-Owner entitlement (`com.apple.private.skylight.universal-owner`, bit 25) it already holds, driving foreign windows atomically over the private `SLSTransaction` opcode stream it has already bound. Across the 12 domains there are roughly **40–45 discrete components** besides Dock; of these the layout/compositor/tiling *spine* is **done**, and the remaining delta is **~18 missing + ~14 partial** components that are overwhelmingly private/restricted-tier *userspace bridging or pure policy*, not server code. The single capability no external client can deliver — forcing an unmodified AppKit app to reflow/redraw **below its declared minimum size** the way Wayland's `xdg-configure` dictates geometry — is a **client-side framework policy patch** (AppKit `_confirmSize:force:` + the SkyLight-client shape cache), still not a WindowServer rewrite. Net: **0% of WindowServer needs rewriting; ~100% of the WM/compositor experience is client-side interception that largely already works; the one true OS-image gap is a narrowly-scoped, reversible client-framework patch.**

---

## 2. WindowServer / SkyLight Scope Decision

### 2.1 The artifact distinction (decisive)

All three lenses independently verified the same binary facts and converge:

| Artifact | What it is | Verified evidence | Rewrite target? |
|---|---|---|---|
| **`…/SkyLight.framework/Resources/WindowServer`** | A **208,512-byte privilege-dropping launcher**. `otool -L` → links only SkyLight + libSystem; `nm` → imports exactly one external symbol `_SLXServer`; `__text` ≈ 1268 bytes; empty `__SLSERVER`/`__CGSERVER` marker sections. It is `main()` → `setegid/seteuid` → `sandbox_init` → tail-call `_SLXServer`. | `com.apple.WindowServer.plist` runs this path | **No.** Rewriting it accomplishes nothing. |
| **SkyLight.framework main binary** | The **actual display server**: CGX/SLS MIG dispatch (~800+ routines across subsystems 29000/30000/32000/33000/34000/35000), the compositor, `CGXConnection` rights model + bit-25 enforcement (`connection_holds_rights_on_window`), and the client-side SLS stubs linked into every app. **No standalone on-disk file** — resident only in `dyld_shared_cache_arm64e.*` (~2922 arm64e exports). | `ls` returns "No such file"; resolves from cache | **No** — it is shared-mapped into and depended on by *every* GUI client; the rational move is to be a client of it. |

"Rewrite WindowServer" therefore actually means "rewrite SkyLight-in-cache," which transitively means re-hosting **CARenderServer**, **CoreDisplay.master**, **iohideventsystem**, **backboard.hid-services**, and **VirtualDisplay** (all published by the `com.apple.WindowServer` LaunchDaemon) — i.e. rewriting the GPU compositor, HID pipeline, and display-driver stack. **Infeasible and pointless**, because Apple already hands total cross-process control to a *client* via Universal Ownership.

### 2.2 Reconciled recommendation: **partial / selected-subsystem, client-side**

The "full rewrite" lens self-defeats (buys nothing Universal Ownership lacks, at the cost of re-hosting the entire graphics stack). The "interception-only" and "partial pragmatist" lenses agree on everything except the framing of one item. The reconciled single answer:

**Keep and drive Apple's SkyLight compositor as Universal Owner; replace only userspace *agents* (Dock — done; Stage Manager/WindowManager tiler; status bar; wallpaper; Mission Control) as clients/agents; and land exactly ONE selective client-framework policy patch for below-minimum geometry authority.**

Concrete mechanism (highest tier per OmniBlack's Restricted > Private > Public rule):

- **Ownership acquisition (Restricted):** hold `com.apple.private.skylight.universal-owner`; claim via `_SLSSetUniversalOwner` → MIG **30001** `_XSetUniversalOwner` (sets `CGXConnection` flags **bit 25 / 0x02000000** at +0x88); delegate to helpers via MIG **30002** `_XSetOtherUniversalConnection` (no target-entitlement check). Both already bound in `OmniBridge.c:209-210`.
- **Dock role (Restricted):** `bootstrap_check_in` on **`com.apple.dock.server`**, answering the 52 MIG routines 96500–96551. *Done.*
- **All window control (Private, authorized by bit 25 at Barrier B):** `SLSTransaction*` opcode stream — 0x01 transform, 0x02 alpha, 0x03 order, 0x04 lockedBounds, 0x0A system-level, 0x12 move-to-managed-space, 0x1C space-transform, 0x2A managed-display-current-space, plus macOS-27 0x8C `TrustedForObscuring` / 0x8E `TouchCornerResizeRegion` — committed via MIG **30429** `_XTransactionCommitAsync`. *Done.*
- **State reads (Private, unentitled):** `SLSCopyManagedDisplaySpaces`, `SLSGetActiveSpace`, `SLSCopyWindowsWithOptionsAndTags`, `SLSWindowQueryCreate`, `SLSGetWindowLevel/Type/Tags`, `SLSGetConnectionIDForPSN`.
- **The one genuine OS-image item (client-framework, Restricted delivery):** neutralize AppKit's two `-[NSWindow _confirmSize:force:]` (force=false) call sites inside `_resizeFromWindowManagerWithTargetGeometry:springSettings:completion:` and the SkyLight owned-connection shape-cache skip branches, delivered as a staged `dyld_shared_cache_arm64e.01` image and driven through the entitlement-gated `com.apple.windowmanager.external` / `_WMClientResizeWindowRequest` callback. **This is client-side, not WindowServer, and remains UNPROVEN for global/boot deployment.**

> **Correction folded in (from layout-tiling verifier):** the tiling XPC receiver lives in **`WindowManager.framework`** (`AdminXPCListener` / `WindowManagerXPCTilingPositionRequest`, 21 fixed positions), while the *client-side* `_WMClientResizeWindowRequest` protocol lives in **`WindowManagement.framework`**. The 21-position enum is NOT arbitrary-rectangle capable, so it cannot back BSP/scrollable layout by itself.

---

## 3. Component Inventory (all 12 domains)

Status/necessity/difficulty reflect verifier-corrected values. "n/a" API tier = pure userspace/POSIX (no macOS integration point, hierarchy rule inapplicable). Speculative/MIG-only symbols are marked *(spec)*.

### Domain 1 — Compositor core
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Scene composition / render server | WindowServer + CARenderServer (restricted daemon; inherited) | done (inherited) | core | — |
| Atomic commit pipeline | `SLSTransactionCreate/Commit` (private) / MIG 30429 | **done** | core | hard |
| Geometry & transform | `SLSTransactionSetWindowTransform/3D/LockedBounds` (private) | **done** | core | hard |
| Z-order / sub-level | `SLSTransactionOrderWindow` + `SLSSetWindowSubLevel` (private) | partial | core | moderate |
| Per-window alpha + **dim-inactive** | `SLSTransactionSetWindowAlpha` (done); `SLSSetWindowListBrightness` (private, unused) | partial | important | trivial |
| VBlank clock (tier upgrade) | `_SLSGetDisplayLink` (private) replacing public `CVDisplayLink` | partial | core | trivial |
| Occlusion consumption | `SLSPackagesEnableWindowOcclusionNotifications` (private) | partial | important | moderate |
| **Foreign-window corner radius** *(added)* | `SLSTransactionSetWindowCornerRadius/Radii/MaskedCorners` (private) | missing | important | moderate |
| **Server-side blur-behind** *(added; corrects raw-backing-store)* | `SLSTransactionSetWindowContentBlurRadius` / `SLSSetWindowBackgroundBlurRadius` (private) | missing | important | moderate |
| **Drop-shadow suppression/style** *(added)* | `SLSSetWindowShadowAndRimParameters` (private) | missing | important | moderate |
| **Event/clip shape** *(added)* | `SLSSetWindowEventShape` / `SLSSetWindowClipShape` (private) | missing | important | moderate |
| **Live HW capture (tier upgrade)** *(added)* | `SLSHWCaptureWindowList` (private) replacing public `CGWindowListCreateImageFromArray` | missing | important | moderate |
| Damage / scanout / dmabuf substrate | (WindowServer-internal / linux-only) | not-needed | — | — |

*Dropped false positive:* raw `SLSNewWindow` backing store + Metal for blur (blur is a one-call setter). *Symbol fixes:* `_SLDisplayModeGetRefreshRate` (SL, not SLS); window-group symbols are `SLS`-prefixed, not `CGS`.

### Domain 2 — Output / display
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Enumeration & geometry | `SLSGetActiveDisplayList/DisplayBounds/MenubarHeight` (private) | partial (public today) | core | trivial |
| **Output-identity match + per-output config persistence + reapply-on-hotplug** *(added — promoted to core)* | `CGXSaveDisplayConfiguration/RestoreDisplayConfiguration` (private) + UUID/make-model keying | missing | **core** | moderate |
| Multi-monitor arrangement | `SLSBeginDisplayConfiguration/ConfigureDisplayOrigin/Complete` (restricted, entitlement held) | missing | core | moderate |
| Mode-setting | `SLSConfigureDisplayMode/Resolution` (restricted) | missing | important | moderate |
| Per-display scale/HiDPI | scaled-mode selection (restricted); read `backingScaleFactor` | partial | core (reporting) | moderate |
| Refresh query / **VRR enable** | `SLSDisplayGetRefreshTiming` query (private); **VRR-enable setter genuinely UNKNOWN** | missing | important | hard |
| Hotplug event stream | `SLSDisplayRegisterReconfigurationCallbackWithUUID` (private) | partial (public today) | core | trivial |
| Display info/EDID | `SLSCopyDisplayInfoDictionary` (private) | missing | important | moderate |
| Rotation | `SLSSetDisplayRotation` (restricted; no public setter) | missing | nice-to-have | moderate |
| DPMS | `SLSConfigureDisplayEnabled` + `SLSDisplayManagerRequestDisplaysIdle` (restricted) | missing | important | moderate |
| Mirroring | `SLSConfigureDisplayMirrored` (restricted) | missing | nice-to-have | moderate |
| Virtual/headless | `CGVirtualDisplay` / `CDVirtualDisplayCreate` (restricted) | missing | nice-to-have | hard |

*Dropped as non-parity (both refs delegate to userspace / macOS owns):* backlight brightness, gamma/Night-Shift as a display item (belongs to capture-color), ColorSync/ICC, True Tone (linux-only-NA), HDR-enable. *Speculative/absent:* `SLSSetDisplayMirrorMaster`, `SLSSetDisplayPowerState` do not exist.

### Domain 3 — Input devices
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Global key event tap | `SLSEventTapCreate` (private, 7-arg) + `SLSSetEventTapTimeout(0)` | partial | core | moderate |
| Symbolic-hotkey arbitration | `SLSSetSymbolicHotKeyEnabled` / `SLSIsEventMatchingSymbolicHotKey` (private) | partial | core | moderate |
| Keyboard layout / keycode translation | TIS* (HIToolbox) + **`UCKeyTranslate` in CarbonCore** *(corrected)* (public — no higher tier) | missing | important | moderate |
| Multitouch ingestion | MultitouchSupport `MTRegisterContactFrameCallbackWithRefcon` (private) | **done** | core | moderate |
| Cursor theming | `SLSRegisterCursorWithImages` / `SLSSetCursorScale` (private) | missing | nice-to-have | moderate |
| Cursor visibility / auto-hide | `SLSHideCursor/ShowCursor` (private) | missing | nice-to-have | trivial |
| Pointer warp-on-focus | `SLSWarpCursorPosition` (private) | missing | important | trivial |
| Pointer constraints / relative | `SLSAssociateMouseAndMouseCursorPosition` / `SLSSetCursorRegionLock` (private) | missing | nice-to-have | moderate |
| **Focus-follows-mouse (server-side)** *(corrected target)* | `SLSSetMouseFocusWindow` / `SLSTakeMouseFocusTracking` (private, `mouse-focus-thief` entitlement) — above the tap-loop | partial | core | hard |
| Virtual kbd/pointer injection | `SLSPostKeyboardEvent` / `SLPSPostEventRecordTo` (private); `IOHIDUserDeviceCreate` (restricted) | missing | nice-to-have | moderate |
| Secure-input awareness | `SLSIsSecureEventInputSet` (private) | missing | important | moderate |
| **Switch-events (lid/tablet-mode)** *(added)* | IOKit `AppleClamshellState` / `IORegisterForSystemPower` (public) | missing | nice-to-have | moderate |
| IME relay | (IMKit app-owned) | not-needed | linux-NA | — |

*Dropped false positive:* per-device pointer accel (`IOHIDSetAccelerationWithKey` is global only). *Speculative (MIG-only, entitlement real / symbol absent):* `SLSSynthesizeKeyEvent`, `SLSRegisterGlobalEventMonitor`.

### Domain 4 — Keybinds / hotkeys
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Global interception | `IOHIDEventSystemClientRegisterEventFilterCallback` (restricted, entitlement held) > `SLSEventTapCreate` (private) | partial | core | moderate |
| Chord engine (multi-key, keyUp, flags) | userspace (n/a) | partial | core | moderate |
| Bind→action + spawn/exec | userspace (n/a) | partial | core | moderate |
| Submaps | userspace (n/a) | missing | important | moderate |
| Bind flags/timing (release/repeat/long-press) | userspace + keyUp tap mask | missing | important | moderate |
| Mouse/scroll triggers | `IOHIDEventSystemClient…` (restricted) | partial | important | moderate |
| Media keys | HID Consumer-page filter (restricted); `MRMediaRemoteSendCommand` *(verified real)* | missing | nice-to-have | hard |
| Symbolic-hotkey registry | `SLSSetSymbolicHotKeyEnabled` family (private) | missing | core | hard |
| WS-side hotkey registration | `SLSSetHotKey/WithExclusion` (private) | missing | important | moderate |
| Inhibition + secure-input | `SLSSetGlobalHotKeyOperatingMode` / `SLSIsSecureEventInputSet` (private) | partial | important | moderate |
| System-gesture registration *(corrected: DONE)* | `SLSWindowRegisterForSystemGestures` (restricted) — already issued `main.swift:1636` | **done** (primitive) | important | — |
| **Event injection (pass/sendshortcut)** *(added)* | `SLSPostKeyboardEvent` / `SLPSPostEventRecordTo` (private) | missing | important | moderate |

*Corrections:* `UCKeyTranslate` → `TSMKeyTranslateWithInputSource`; CGS aliases resolve via CoreGraphics re-exports (not dead). *Dropped:* tablet-stylus/tablet-mode/VT/"per-app binds" (not real Hyprland/niri features on macOS hardware).

### Domain 5 — Layout / tiling
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Dwindle/BSP | userspace on `SLSTransactionSetWindowLockedBounds` | **done** | core | trivial |
| Scrollable columns (niri) | userspace | **done** | core | moderate |
| Master layout | userspace | missing | important | moderate |
| Monocle | userspace + `SLSTransactionOrderWindow` | partial | nice-to-have | trivial |
| Tabbed groups | userspace + order/alpha | **done** | important | trivial |
| Floating layer + snapping | userspace + `SLSMoveWindow` | partial | core | moderate |
| Fullscreen/maximize + native-fullscreen suppression | `SLSSpaceGetType==2` detect (private) | partial | core | moderate |
| Pseudotiling | userspace | **done** | nice-to-have | trivial |
| Gaps/struts | usable-area math + `SLSGetDisplayMenubarHeight` | partial | important | trivial |
| Workspace model + rules | userspace + space SLS reads | partial | core | moderate |
| Size constraints vs AppKit min | (see geometry-enforcement) | partial | important | moderate |
| Directional focus/move/swap | userspace | **done** | core | trivial |
| **Geometry ENFORCEMENT (below-min)** | AppKit `_confirmSize:force:` + SkyLight client cache (**client-framework patch**) | partial | core | research-grade |
| **Interactive move/resize/drag-to-retile** *(added)* | userspace + private event tap + insert-hint overlay | missing | core | moderate |
| **macOS Native Window Tiling** *(added)* | `WindowManager.framework` -> `WindowManagerTilingPositionRequest` (Positions 1–21) | missing | important | moderate |
| **Stage Manager Grouping** *(added)* | `WindowManagement.framework` -> `WMStage` / `WMWindowTransaction` | missing | important | moderate |

*Corrections:* AX-Mach client reflow is **private lateral** (same `com.apple.axserver`, no below-min gain), not a restricted tier. *Added-and-disposed:* restricted `SLSSpaceCreateTile` / `SLSSynchronousBridgedWindowManagementOperation` family (`com.apple.private.skylight.windowmanager`, bit 26) — highest tier, but likely OS-tile-model-bound, not arbitrary-rect. *Dropped:* AppKit fullscreen-intercept, non-callable `CGXWindow::shape_window`; unslid addresses = build-specific disassembly, not API.


### Domain 6 — Animation / effects
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Timing engine (spring+bezier) | OmniBlack-own | **done** | core | trivial |
| Per-window opacity policy | `SLSTransactionSetWindowAlpha` (private) | partial | important | trivial |
| Blur-behind | `SLSTransactionSetWindowContentBlurRadius` (private) | missing | important | moderate |
| Drop shadows | `SLSTransactionSetWindowShadowProperties` (private) | missing | nice-to-have | moderate |
| Rounded corners (surface clip) | `SLSTransactionSetWindowCornerRadius` (private) | partial (reads only) | important | moderate |
| Gradient/animated borders | private `CALayer.rimColor` + CA gradient/filters | partial (solid done) | important | moderate |
| Inner glow | `CACFLayerSetFilters` (private) | missing | nice-to-have | moderate |
| Dim inactive/around | `SLSTransactionSetWindowBrightness` / `SLSSetWindowListBrightness` (private) | missing | nice-to-have | trivial |
| Open/move animations | own transform+alpha | done | core | trivial |
| **Close-on-quit animation** *(downgraded from done)* | needs snapshot ghost (below) | **partial** | important | moderate |
| Workspace-swipe | own + space opcodes | **done** | core | moderate |
| **Window-content snapshot / ghost** *(added)* | `SLSHWCaptureWindowList` / `SLSCaptureWindowsContentsToRectWithOptions` (private) | missing | important | moderate |
| Screen shader / gamma grade | `SLSSetDisplayTransferByTable` (private) | missing | nice-to-have | hard |
| Wobbly mesh / tearing | (no macOS hook / architecturally impossible) | not-needed | linux-NA | — |

*Note:* bit-25 / MIG-30001 internals are doc-RE, not symbol-verified (shared-cache-only binary).

### Domain 7 — Spaces / workspaces / overview
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Per-monitor workspace model | userspace overlay on one native space | **done** | core | moderate |
| Native topology query | `SLSCopyManagedDisplaySpaces/GetActiveSpace` (private, unentitled) | **done** | core | moderate |
| Window↔space assignment | `SLSTransactionMoveWindowsToManagedSpace` (restricted) | **done** | core | moderate |
| Per-monitor current-space | `SLSManagedDisplaySetCurrentSpace` (private/restricted) | partial | core | moderate |
| Named/persistent workspaces | userspace config schema | partial | important | moderate |
| Overview/Exposé | OverviewLayoutEngine + `SLSHWCaptureWindowList` thumbs | partial | core | hard |
| **Native MC hotkey/gesture disarm** | `SLSSetSymbolicHotKeyEnabled` family (private) | missing | core | moderate |
| **Native macOS window-tiling coexistence/disarm** *(added)* | detect `SLSSpaceGetType` tile-space (private); disarm via `com.apple.WindowManager` defaults (public) | missing | core | moderate |
| Special/scratchpad | SpecialWorkspaceManager (userspace) | **done** | important | moderate |
| Proxy-surface capture | `SLSHWCaptureSpace/WindowList` (private) | partial | important | hard |
| Per-space wallpaper | `com.apple.dock.server` MIG 96547/96548 (restricted, owned) | partial | important | hard |
| Workspace-state IPC export | JSON-RPC event stream (userspace) | partial | important | moderate |
| Space-management-mode / fullscreen-type | `SLSGetSpaceManagementMode` (private) | partial | nice-to-have | moderate |

*Correction (authoritative):* The persistent misconception that "CGS space symbols were removed in macOS 13+" is **COMPLETELY FALSE**. CoreGraphics (`/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics`) contains a direct Mach-O load command `LC_REEXPORT_DYLIB` pointing directly to `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`, dynamically re-exporting **all 911 CGS/SLS symbols** into the public dynamic linker namespace. All legacy and modern space APIs (`CGSSpaceCreate`, `CGSSpaceDestroy`, `CGSSpaceAddWindowsAndRemoveFromSpaces`, `CGSAddWindowsToSpaces`, `CGSRemoveWindowsFromSpaces`, `CGSGetActiveSpace`, `CGSCopyManagedDisplaySpaces`, `CGSSpaceGetType`, `CGSSpaceGetTransform`, `CGSManagedDisplaySetCurrentSpace`, `CGSManagedDisplaySetIsAnimating`) remain dynamic re-exports, resolve cleanly via `dlsym(RTLD_DEFAULT)`, and can be linked directly at build time. The failure observed by unentitled callers is **NOT symbol absence**, but **server-side entitlement gating**: WindowServer/Dock inspects caller audit tokens and enforces `com.apple.private.dock.spaces` and `com.apple.private.skylight.universal-owner` (bit 25 / `0x02000000` in `CGXConnection->flags`), rejecting unentitled clients with `kCGErrorCannotComplete` (1002). Holding bit 25 grants full, unrestricted access to these re-exported space symbols. *Dropped false positives:* menu-bar reset on switch (one-native-space model → owner never changes), WorkspacesObserver-for-bars.

### Domain 8 — Shell surfaces / layer-shell
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Layer-shell abstraction (levels/sublevels) | `SLSSetWindowLevel` (restricted system levels) + `SLSSetWindowSubLevel` (private) + `SLSNewWindow` | partial | core | moderate |
| Exclusive zones/struts *(corrected: partial)* | `SLSGetDisplayMenubarHeight` + `SLSSetDockRectWithReason` (private) | **partial** | core | moderate |
| Per-layer focus | `SLSSetWindowLevelsForActivation` (private) | missing | important | moderate |
| Status-bar surface | `SLSTransactionSetWindowSystemLevel` (restricted) | **done** (level tier; **content uses public CGWindowList — violation**) | core | trivial |
| Wallpaper surface | dock.server 96547/96548 (restricted, owned) + `SLSSetWindowTags` desktop bit | partial | important | moderate |
| Menu-bar (coexist) | `SLSGetDisplayMenubarHeight` / `SLSSetMenuBarInsetAndAlpha` (private) | missing | important | moderate |
| Notification/OSD (own toasts) | Top-layer surface + `SLSPostBroadcastNotification` *(corrected name)* | missing | nice-to-have | hard |
| On-screen overlays (hotkey/error) | overlay/shield levels (restricted) + AppKit | missing | important | moderate |
| Panel blur/vibrancy | `SLSSetWindowBackgroundBlurRadius` (private) | missing | important | moderate |
| Popup/subsurface hosting | `SLSTransactionOrderWindow` + AppKit child windows | missing | important | trivial |
| **Session-lock / shield surface** *(added)* | `SLSSessionIDSetScreenLockWindowID`, `SLShieldingWindowLevel` (restricted) — coexist w/ loginwindow | missing | important (coexist) | research-grade |

*Dropped:* menu-bar **replace** (needs unheld `menu-bar-manager` entitlement), control-center, launcher (both refs ship none). IME popup = non-gap (AppKit provides).

### Domain 9 — Session / lock / idle
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| **Session lock — DELEGATE** *(split from nice-to-have)* | loginwindow `SACLockScreenImmediate:` (restricted) + observe `com.apple.screenIsLocked/Unlocked` | missing | **important** | trivial |
| Session lock — custom shield surface | `SLSSessionIDSetScreenLockWindowID` + MIG 29011 (restricted) | missing | nice-to-have | research-grade |
| Idle detection/notify | `SLSSecondsSinceLastInputEvent` (private) | missing | important | trivial |
| Idle inhibit / keep-awake | `IOPMAssertionCreateWithName` (public — no higher tier) | missing | important | trivial |
| DPMS/output power | `DisplayServicesSetPowerMode` (private) + `SLSDisplayManagerRequestDisplaysIdle` (restricted) | missing | important | moderate |
| Lock-state broadcast | `com.apple.screenIsLocked/Unlocked` + `kSLSCoordinatedScreenLockNotificationName` | missing | nice-to-have | hard |
| **System suspend (bindable)** *(added)* | `IOPMSleepSystem` (public — no alt) | missing | important | trivial |
| Idle dim / screensaver / lid-react | CoreBrightness / loginwindow SAC (private/restricted) | missing/not-needed | nice-to-have | moderate |

*Dropped:* MIG 34007 `_XInvoke77298158` (obfuscated stub, unverified) — use `DisplayServicesSetPowerMode`. Idle-dim + screensaver-hosting + custom-lock-surface are gold-plating (exceed both refs).

### Domain 10 — IPC / config / CLI
| Component | tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Control socket + JSON-RPC/CLI | n/a (POSIX) | **done** | core | trivial |
| **Push event stream (socket2/EventStream)** | source: `SLSRegisterConnectionNotifyProc` (private, bridged); transport: userspace | missing | **core** | moderate |
| Per-noun introspection queries | n/a | partial | important | moderate |
| Generic dispatch + broader actions | n/a | partial | important | moderate |
| Runtime config mutation (keyword/getprop) | n/a | missing | important | moderate |
| Command batching | n/a | missing | nice-to-have | trivial |
| Config parser + hot reload | n/a | **done** | core | trivial |
| Config composition + autostart (include/exec-once) | n/a (`posix_spawn`) | missing | important | moderate |
| Config-error surfacing over IPC/OSD | n/a | partial | important | moderate |
| Notify/OSD command | n/a | missing | nice-to-have | moderate |
| CLI pickers + completions | n/a | partial | important | moderate |
| Runtime `output` command | `SLSConfigureDisplayMode` (private) | missing | nice-to-have | hard |
| **`validate` subcommand (no-daemon)** *(added)* | n/a | missing | important (niri parity) | trivial |
| **Keyboard-layout query/switch/event** *(added)* | TIS/HIToolbox (public) | missing | nice-to-have | moderate |

### Domain 11 — Window lifecycle / rules / foreign
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Foreign-toplevel enumeration | `SLSWindowQueryCreate` / `SLSCopyWindowsWithOptionsAndTags` (private/unentitled) | **done** | core | moderate |
| Classification (tile/float/dialog) | `SLSGetWindowLevel/Type/Tags/ParentID` (private) | **done** | core | hard |
| **New-window/destroy/title lifecycle** | geometry half: `SLSRegisterConnectionNotifyProc` (private); **create/destroy half: public AX + TCC — hierarchy violation** | partial | core | research-grade |
| Rules engine (v2) | userspace | partial | core | moderate |
| **Window-specific raise** | `SLPSSetFrontProcessWithOptions` (done) + **`SLPSPostEventRecordTo` synthetic pair (missing)** (private) | partial | core | moderate |
| App/PSN/connection identity | NSRunningApplication (public) + `SLSGetConnectionIDForPSN` (private) | done | important | trivial |
| Non-native quirk/exclusion (XWayland analog) | WindowFilterMatrix + `SLSGetWindowLevel/Type` (private) | partial | important | moderate |
| New-window space routing | `SLSTransactionMoveWindowsToManagedSpace` (restricted) | done | important | moderate |
| **Per-window miniaturize/deminiaturize** *(added)* | AX notif (public) or minimized tag via `SLSWindowIteratorGetTags` (private) | missing | important | moderate |
| **Native-fullscreen enter/exit as unmanage** *(added)* | `SLSSpaceGetType==2` on notify 1508 (private) | missing | important | moderate |

*Correction:* AX create/destroy signal is **public-AX/TCC tier**, the domain's largest hierarchy violation. `__AXUIElementGetWindow`/`__LSASNCreateWithPid` export with double underscore.

### Domain 12 — Capture / screencast / color
| Component | macOS RE target + tier | Status | Necessity | Difficulty |
|---|---|---|---|---|
| Self/window capture (Overview) | `SLSHWCaptureWindowListInRect` (private) + `screencapturedirect` entitlement (restricted, **held by Dock.app**) — TCC bypass under SIP-off | partial (**public CGWindowListCreateImageFromArray today — violation**) | important | moderate |
| Continuous capture stream | `SLSHWCaptureStreamCreateWithWindow` (private) | missing | nice-to-have | moderate |
| Screenshot UI | reuse capture + region overlay | missing | nice-to-have | moderate |
| External screencast provider | (SCK/replayd OS-owned) | not-needed | linux-NA | — |
| **Capture privacy / block-out** | `SLSSetWindowSharingState` / `SLSSetWindowCaptureExcludeShape` (private, `capturegroupmodifier`) | missing | important | moderate |
| Gamma / Night Shift | `SLSSetDisplayTransferByTable` (private) / `CBBlueLightClient` | missing | nice-to-have | moderate |
| **Screen zoom/magnification** *(added)* | `SLSSetZoomParameters` family (private) | missing | nice-to-have (Hyprland) | moderate |
| **Transition freeze-frame snapshot** *(added; = animation ghost)* | `SLSHWCaptureWindowListToIOSurfaceProxied` (private) | missing | important | moderate |
| CTM / color-mgmt / HDR | `_CoreDisplay_SetAccessibilityMatrix` / `SLSEnableHDR` (private) | missing | nice-to-have (niri skips all three) | hard |

*Corrections:* `/usr/sbin/screencapture` does **not** hold `screencapturedirect` on 27.x (SCK+TCC client) — **Dock.app** is the confirmed holder. `_SLSCopyCaptureGroup` does not exist. `_WSCallerHasDirectScreenCaptureAllowed` + "bit 28" are RE-inferred, not confirmed. `SLSSetDisplayGammaTable` → real is `SLSSetDisplayTransferByTable`.

---

## 4. What Is Already Covered (the delta becomes clear)

**Fully done (do not rebuild):**
- **Compositor spine** — atomic `SLSTransaction` commit, window transform/3D, locked-bounds, z-order, per-window alpha, macOS-27 opcodes 0x8C/0x8E.
- **Layout brains** — Dwindle/BSP (splits, preselect, swap/rotate, pseudo, tabbed groups), niri scrollable ribbon (consume/expel, preset widths, 2-pass axis solver, center modes), directional focus/move/swap, special-workspace/scratchpad.
- **Animation timing** — Newton-Raphson cubic-bezier, closed-form spring physics with velocity-preserving retarget, RE'd MissionControl curves, popin/slide/fade/genie styles, 120 Hz loop, workspace-swipe.
- **Ownership + Dock** — `com.apple.dock.server` (52 routines), Universal-Owner claim (bit 25), per-space wallpaper MIG plumbing.
- **Discovery + classification** — private `SLSWindowQuery` enumeration, level/type/tag/parent classification (AX-free), app identity via NSRunningApplication + `SLSGetConnectionIDForPSN`, cross-space window routing.
- **Input source** — MultitouchSupport contact ingestion + gesture engine, system-gesture registration (issued), private event tap.
- **Shell** — status-bar surface at restricted system level, single-focused hardware border (`CALayer.rimColor`).
- **Foundation** — AF_UNIX JSON-RPC + token CLI transport, bespoke TOML parser + robust hot-reload watcher, WindowServer event observer (geometry/order/focus/space).

**Everything a Hyprland/niri user *feels* on day one — atomic tiling, scrollable columns, workspaces, swipe, spring animation, borders, gaps, focus, scratchpads — already works through the interception-only model.**

---

## 5. Critical Path (highest-necessity missing/partial, ordered)

1. **Push event stream over IPC** *(core, moderate)* — the single biggest cross-cutting gap; bars/pagers/overview all depend on it. Source already exists (`SLSRegisterConnectionNotifyProc` bridged in OmniBridge; `WindowServerEventObserver`); build persistent-connection mode + subscriber registry + full-state-then-delta encoder (niri `state.rs` template). Unblocks config-error events (D9), workspace export (D7), CLI follow-mode (D10).
2. **Window-specific raise** *(core, moderate)* — chain `SLPSPostEventRecordTo(&psn, …)` synthetic window-activated + window-raise records after `SLPSSetFrontProcessWithOptions`; without it multi-window apps front but keep the wrong key window. Also the injection primitive for keybind `pass`/`sendshortcut` (D4).
3. **Symbolic-hotkey + native-tiling/MC disarm** *(core, moderate)* — enumerate `SLSGetSymbolicHotKeyValuesAndStates`, `SLSSetSymbolicHotKeyEnabled(false)` for the chords OmniBlack rebinds (Ctrl-arrows, Ctrl-Up, ⌘-Space), guard with `SLSIsEventMatchingSymbolicHotKey`, restore-on-exit; plus disarm native macOS edge-drag tiling (`com.apple.WindowManager` defaults) and detect tile-spaces (`SLSSpaceGetType`). No Linux analog and the biggest keybind/overview correctness gap.
4. **keyUp/flagsChanged tap mask + chord engine** *(core, moderate)* — add keyUp to the mask to unlock release/repeat/long-press binds, modifier tracking, multi-key chords, spawn/exec, and swallow of the intercepted keyUp.
5. **Multi-monitor: output-identity match + per-output config + reapply-on-hotplug** *(core, moderate)* — `CGXSaveDisplayConfiguration/RestoreDisplayConfiguration` keyed by UUID/make-model-serial; then arrangement via restricted `SLSBeginDisplayConfiguration/ConfigureDisplayOrigin/Complete` (entitlement `displaycontrol` already held). This is the actual heart of "multi-monitor just works."
6. **Window-content snapshot / ghost** *(important, moderate)* — `SLSHWCaptureWindowList` → owned IOSurface, animate after surface teardown. Simultaneously fixes close-on-quit animation (D6), resize crossfade, live Overview thumbnails (D7), and moves capture off the public `CGWindowListCreateImageFromArray` (D12 tier violation).
7. **Focus-follows-mouse (server-side)** *(core, hard)* — prefer `SLSSetMouseFocusWindow`/`SLSTakeMouseFocusTracking` (`mouse-focus-thief` entitlement) over a tap-driven refocus loop.
8. **Exclusive-zones generalization + layer-shell abstraction** *(core, moderate)* — replace hardcoded 25/32 px inset with per-side struts fed by `SLSGetDisplayMenubarHeight` and declared LayerSurface zones; publish OmniBlack's rect via `SLSSetDockRectWithReason`.
9. **Pointer warp-on-focus** *(important, trivial)* — single `SLSWarpCursorPosition` in the focus path.
10. **Session lock (delegate) + idle + DPMS + suspend** *(important, trivial–moderate)* — `SACLockScreenImmediate:` + observe `com.apple.screenIsLocked/Unlocked`; `SLSSecondsSinceLastInputEvent` idle poller; `DisplayServicesSetPowerMode` DPMS; `IOPMSleepSystem` bindable suspend; `IOPMAssertionCreateWithName` keep-awake.
11. **Effect parity (rounding/blur/shadow/dim)** *(important, moderate)* — append `SLSTransactionSetWindowCornerRadius` / `SLSTransactionSetWindowContentBlurRadius` / `SLSSetWindowShadowAndRimParameters` / `SLSSetWindowListBrightness` to the existing per-frame transaction (rounding **gated on the foreign-window ownership probe** — see risks).
12. **Below-minimum geometry enforcement** *(core, research-grade — LAST)* — the one true OS-image item; staged shared-cache patch of AppKit `_confirmSize:force:` + SkyLight client cache, driven via `com.apple.windowmanager.external`. Gate behind a proven-recoverable-boot deployment; keep the patched surface minimal.

---

## 6. Open RE Risks / Unverified Assumptions

- **Foreign-window rounding/shadow ownership contract** — `SLSTransactionSetWindowCornerRadius` and `SLSSetWindowShadowAndRimParameters` are verified exports, but OmniBlack's own `Unused-SkyLight-opportunities.md` flags "no demonstrated permission/ownership contract for arbitrary app windows." Must runtime-probe whether the Universal-Owner right authorizes these on foreign surfaces before shipping; keep the overlay-rim fallback.
- **VRR/adaptive-sync ENABLE toggle** — genuinely unresolved. Only VRR *query* (`SLSIsDisplayModeVRR`) and timestamp APIs surfaced; no enable *setter* exists in CoreDisplay/SkyLight exports. Do not invent one. (HDR-enable, by contrast, has real symbols.)
- **Doc-RE vs symbol-verified** — bit-25 / `connection_holds_rights_on_window` / `_XSetUniversalOwner` MIG-30001/30002 internals are reversed from docs, not statically confirmable (SkyLight + on-disk WindowServer are stub/cache-only; `nm`/`strings` fail). What **is** verified: `SLSSetUniversalOwner` exports, and `com.apple.private.skylight.universal-owner=true` is in `entitlements.plist`. All numeric MIG routine IDs across every domain are OmniBlack-catalog data, internally consistent but not independently confirmable against the running WindowServer.
- **Private-tier symbol-name hygiene** — verifiers caught multiple wrong names now corrected: `_SLDisplayModeGetRefreshRate` (not SLS), SLS-prefixed window-group symbols (not CGS), `UCKeyTranslate` lives in CarbonCore + `TSMKeyTranslateWithInputSource` on 27.x, `SLSPostBroadcastNotification` (not CGS), `SLSSetDisplayTransferByTable` (not `SLSSetDisplayGammaTable`); non-existent: `_SLSCopyCaptureGroup`, `SLSSetDisplayMirrorMaster`, `SLSSetDisplayPowerState`, MIG 34007. Speculative-but-entitlement-real (MIG-only, no callable export): `SLSSynthesizeKeyEvent`, `SLSRegisterGlobalEventMonitor`, `SLSCaptureDirectTouchEvents`, `screencapturedirect` gate function name.
- **AX-tier lifecycle dependency** — new-window CREATE/DESTROY and title-change still ride public AXObservers (TCC Accessibility) — the domain's largest hierarchy compromise (yabai-equivalent, out-of-process, not prohibited injection). The proposed private SLS window-created/destroyed notify **with app+title context is UNPROVEN** — no such event constant is derivable from exports or decompiled SkyLight; treat as a research task, not a deliverable.
- **CGS-not-removed** — the claim that CGS space symbols were removed in macOS 13+ is **false**; CoreGraphics re-exports all 911 CGS/SLS symbols via `LC_REEXPORT_DYLIB` pointing to SkyLight. The restriction is server-side entitlement gating (`com.apple.private.dock.spaces` / bit 25 universal owner), not symbol removal. Any cleanup premised on "dead CGS fallbacks" is misguided (they resolve cleanly via re-exports).
- **Below-minimum patch deployment** — proven only as an offline private-cache fixture (`DYLD_SHARED_REGION=private`), never a booted system-wide activation. Host is Authenticated-Root **enabled** with a sealed read-only APFS snapshot; `csr_get_active_config=0x6f` lacks the APPLE_INTERNAL bit; `update_dyld_shared_cache` is a no-op stub. Needs Image4/Cryptex1 manifest + trust-cache work and a *recoverable-boot gate* before any install. Also unproven for **arbitrary rectangles** (only fixed 21-position tiling) and **cross-toolkit** (non-AppKit) apps.
- **Universal-Owner exclusivity** — `_sUniversalOwnerConnectionID` is single-owner; Apple's Dock must be unloaded to claim it, and a watchdog must restore it on crash or the session is uncontrollable. True coexistence with Apple's shell is limited by design.
- **ABI/PAC + version brittleness** — every unslid address and opcode is pinned to build **26B5091g** and must be re-derived per OS update; known sharp edges include a `SLSWindowQuerySetValue` PAC trap and by-value `CGAffineTransform` SIGSEGV. This build-brittleness is itself the strongest argument for depending on Apple's server rather than reimplementing it.

---

*Bottom line for the user: besides Dock you are not rewriting WindowServer at all. You are reverse-engineering and driving ~40 client-side subsystems — of which the compositor/layout/animation spine is already done — and the residual is private/restricted SLS bridging plus one narrowly-scoped, still-unproven client-framework geometry patch.*