# Project: macOS 27.2 Status Bar Reverse Engineering & Verification Harness

## Architecture
- **Target OS**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`)
- **Target Frameworks & Daemons**:
  - `/System/Library/PrivateFrameworks/SkyLight.framework` (`WindowServer`, `SLSTransaction`, `SLSMenuBarAgentManager`)
  - `/System/Library/CoreServices/ControlCenter.app` (`com.apple.controlcenter.statusitems`, `com.apple.menuextra.*`)
  - `/System/Library/CoreServices/MenuBarAgent.app` (`MenuBarCore`, `com.apple.MenuBarAgent.systemservices`, `com.apple.appkit.status-items`)
  - `/System/Library/CoreServices/SystemUIServer.app` (`com.apple.systemuiserver.statusitems`)
  - `/System/Library/PrivateFrameworks/ChronoServices.framework` & `ChronoCore` (`chronod`, `com.apple.chronoservices`)
  - `/System/Library/PrivateFrameworks/WidgetRenderer.framework` (`WRWidgetRendererServiceXPCServer`, `LiveWidgetContentViewController`)
  - `/System/Applications/Weather.app/Contents/Library/LoginItems/WeatherMenu.app` (`com.apple.weather.menu`)
- **Target Deliverable Directory**:
  `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/`
  - `01_skylight_menubar_architecture.md`: Deep dive on SkyLight SPIs, window levels, window tags, transaction batching.
  - `02_controlcenter_statusitem_ipc.md`: ControlCenter, MenuBarAgent, BaseBoard BSService domains, NSSceneStatusItem, slot arbiter layout.
  - `03_widgets_chronoservices_weather.md`: WidgetKit, ChronoServices, ExtensionKit, Weather invocation, floating surface presentation.
  - `04_omniblack_cleanroom_blueprint.md`: Full architectural specification for OmniBlack to own and emulate the top status bar.
  - `SkyLight_StatusBar_SPI.h`: Complete compilable C header prototypes.
  - `StatusBarSPI.swift`: Compiling Swift 6 SPI declarations (`-strict-concurrency=complete`, zero warnings, zero stubs).
  - `StatusBarTestHarness.swift`: Runnable standalone verification test harness demonstrating live discovery, registration, and widget trigger.
  - `README.md`: Master index and executive summary.

## Feature Inventory
| # | Feature | Description | Milestone | Status |
|---|---------|-------------|-----------|--------|
| 1 | SkyLight Menu Bar Ownership & SPIs | Disassembly of `getMenuBarOwnerProcessRec`, `_LSCopyFrontUIApplication`, `_XRegisterMenuBarAgent`, `SLSMenuBarAgentManager`, and `SLSSetUniversalOwner` | M1 | DONE |
| 2 | Transactional Status Item Registration | Disassembly of `SLSTransactionSystemStatusBarRegisterSortedWindow` (opcode 0x3a), 0x3b, 0x3c, 0x3d, 0x3e, 0x87, and server-side verification | M1 | DONE |
| 3 | Window Levels, Tags & Companion Sync | `kCGStatusWindowLevel` = 25, complete 64-bit window tag recovery (`WSWindowTagBitMask`), `SLSTransactionSetMenuBarCompanionWindow` (0x61) | M1 | DONE |
| 4 | MenuBarAgent & BaseBoard Scene Hosting | AppKit `NSSceneStatusItem`, Mach service `com.apple.MenuBarAgent.systemservices`, domain `com.apple.appkit.status-items`, external position management | M2 | DONE |
| 5 | Scene Settings & BaseBoard Actions | Decompiled `NSStatusItemSceneClientSettings` (16 properties), `NSStatusItemSendEventAction`, drag, navigate, and visibility actions | M2 | DONE |
| 6 | Slot Negotiation & Layout Math | Empirical constants from `MenuBarElementSlotArbiterComponent` (30pt height, 14pt margin, 10pt item spacing, notch clearance) | M2 | DONE |
| 7 | ChronoServices & WidgetRenderer Engine | BSService domain `com.apple.chrono`, `WRWidgetRendererServiceXPCServer`, `LiveWidgetContentViewController`, and ExtensionKit sandboxing | M3 | DONE |
| 8 | Weather Status Item & Surface Presentation | `WeatherMenu.app`, `TransparentPanel` (Layer 25, Bounds {2010, 29, 332, 1411}), `weatherd` IPC, and `WidgetSyncManager` | M3 | DONE |
| 9 | Compiling Swift 6 SPI Declarations | Strict concurrency compliant Swift 6 SPI definitions, types, enums, protocols, zero stubs, zero warnings | M4 | DONE |
| 10 | C Header Prototypes | Production-ready `SkyLight_StatusBar_SPI.h` with exact function signatures, opcodes, types, and entitlement comments | M4 | DONE |
| 11 | OmniBlack Clean-Room Blueprint | Actor-isolated, zero-injection, zero-swizzling architecture specification adhering to Restricted > Private > Public API priority | M4 | DONE |
| 12 | Standalone Verification Test Harness | Runnable Swift 6 test harness executing live window creation, level 25 assignment, tag application, transaction commit, and item discovery | M4 | DONE |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Survey & System Exploration | Parallel reverse engineering of SkyLight, ControlCenter IPC, and Widgets | none | DONE |
| M1 | Documentation & Blueprint Synthesis | Generate all 4 reverse-engineering markdown specifications and master README | M0 | DONE |
| M2 | Clean-Room Headers & Swift 6 SPIs | Author `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift` | M1 | DONE |
| M3 | Runnable Test Harness Implementation | Author `StatusBarTestHarness.swift` and verify on live macOS 27.2 host | M2 | DONE |
| M4 | Multi-Agent Review & Forensic Audit Gate | Independent verification by Reviewers, Challengers, and Forensic Auditor | M3 | DONE (Gate: PASS) |

## Code Layout & Deliverables
- Target Directory: `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/`
  - `01_skylight_menubar_architecture.md`
  - `02_controlcenter_statusitem_ipc.md`
  - `03_widgets_chronoservices_weather.md`
  - `04_omniblack_cleanroom_blueprint.md`
  - `SkyLight_StatusBar_SPI.h`
  - `StatusBarSPI.swift`
  - `StatusBarTestHarness.swift`
  - `README.md`
