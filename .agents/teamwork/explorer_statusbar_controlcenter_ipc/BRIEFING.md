# BRIEFING — 2026-09-26T00:32:00Z

## Mission
Reverse engineer ControlCenter.app, SystemUIServer, MenuBarAgent, and AppKit status bar client implementations on macOS 27.2 for status item registration, slot negotiation, spacing, icon rendering, and event dispatch.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse engineer, protocol analyst
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc
- Original parent: 10b3b78d-dc89-4634-b068-3411e74386a9
- Milestone: ControlCenter & Status Item IPC Reverse Engineering

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Strictly read-only analysis of system binaries, frameworks, and daemons
- Adhere to OmniBlack API Hierarchy (Restricted > Private > Public)
- No in-process injection or swizzling

## Current Parent
- Conversation ID: 10b3b78d-dc89-4634-b068-3411e74386a9
- Updated: 2026-09-26T00:32:00Z

## Investigation State
- **Explored paths**:
  - `/System/Library/CoreServices/ControlCenter.app`
  - `/System/Library/CoreServices/MenuBarAgent.app`
  - `/System/Library/CoreServices/SystemUIServer.app`
  - `/System/Library/Frameworks/AppKit.framework` (`NSStatusBar`, `NSStatusItem`, `NSSceneStatusItem`, `NSCGSStatusItem`, `NSLocalStatusItem`, `NSStatusBarWindow`, `NSStatusItemHost`, `NSStatusItemHostingView`)
  - `/System/Library/PrivateFrameworks/MenuBarClient.framework` & `MenuBarClientCore.framework`
  - `/System/Library/PrivateFrameworks/SkyLight.framework`
- **Key findings**:
  - Modern macOS 27.2 has transitioned status items from legacy CGS/SystemUIServer to **Scene-based hosting via FrontBoard/BaseBoard**: AppKit instantiates `NSSceneStatusItem` connecting to `com.apple.MenuBarAgent.systemservices` under workspace service `com.apple.appkit.status-items`.
  - Discovered 4 key Scene protocols: `NSStatusItemSceneClientSettings`, `NSStatusItemSceneHostSettings`, `NSStatusItemVariantSceneSettings`, `NSClientStatusItemVariantSceneSettings`.
  - Discovered 5 BaseBoard action schemas: `NSStatusItemSendEventAction`, `NSStatusItemStartDragAction`, `NSStatusItemNavigateAction`, `NSStatusItemChangeVisibilityAction`, `NSStatusItemUpdateVariantAction`.
  - Discovered MenuBarAgent XPC services & protocols: `MBMenuBarItemXPCServer`, `MBMenuBarItemXPCClient`, `MBControlCenterItemsXPCServer`, `MBControlCenterItemsXPCClient`, `MBSystemBannerXPCServer`.
  - Identified WindowServer / SkyLight status bar primitives: `kCGStatusWindowLevel` = 25, `SLSSystemStatusBarNavigateFromWindow`, `SLSCopySystemStatusBarMetrics`, `SLSTransactionSetMenuBarOverrideStatusBarClipping`.
  - Formulated clean-room external compositor hosting architecture for OmniBlack without per-process injection or swizzling.
- **Unexplored areas**: None. All core requirements investigated and verified against live Darwin 27.2 arm64e runtime.

## Key Decisions Made
- Fully documented modern scene-based IPC architecture alongside legacy CGS fallback and ControlCenter coordination.
- Established OmniBlack hosting blueprint utilizing BSServiceConnectionListener emulation + CGSWindowID layout management.

## Artifact Index
- `DISPATCH.md` — Assignment instructions
- `BRIEFING.md` — Situational awareness
- `progress.md` — Liveness heartbeat
- `analysis.md` — Comprehensive technical reverse-engineering findings and decompilation
- `handoff.md` — Final handoff report conforming to 5-component protocol
