# Project: OmniBlack Complete Feature Suite (R1–R7)

## Architecture
- Layer 1: Mach IPC & Watchdog Supervisor (`OmniBridge`, `omniblack-watchdog`, `MachDockServer`)
- Layer 2: GPU Compositor & Hardware Scaling Transforms (`SLSTransaction`, `WindowTransactionContext`, `CompositorAnimationLoop`)
- Layer 3: Physics Engine & Spatial Tiling (`DwindleTree`, `DwindleNode`, `DwindleLayoutEngine`, Tabbed Containers)
- Layer 4: Hardware UI, Single-Border Window & Obsidian Shell (`HardwareBorderManager`, `CALayer.rimColor`)
- Layer 5: Configuration & Hot-Reloading Engine (`OmniConfig.swift`, `ConfigWatcher.swift`, native TOML parser)
- Layer 6: Restricted SkyLight Hotkey Engine (`_SLSEventTapCreate`, `SkyLightHotkeyEngine`, event taps)
- Layer 7: Runtime IPC Socket Server & CLI Client (`~/.config/omniblack/omniblack.sock`, JSON-RPC, `omniblackd msg`)

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | Tabbed Containers Data Model | `DwindleNode` with `tabbedWindows`, `activeTabIndex`, `isTabbed` | M1 | ORIGINAL_REQUEST R1 |
| 2 | Tabbed Tree Operations | `groupIntoTab`, `groupInDirection`, `ungroup`, `cycleTab`, `selectTab`, `moveWindowInDirection` | M1 | ORIGINAL_REQUEST R1 |
| 3 | Tabbed Window Layout & Z-Order | Bounding rect sharing, atomic `.above`/`.below` ordering in `applyLayout` | M1 | ORIGINAL_REQUEST R1 |
| 4 | Strict Single-Border Enforcement | `singleBorderOnly = true`, remove legacy multi-border dicts, order out on focus loss | M2 | ORIGINAL_REQUEST R2 |
| 5 | Native Swift TOML Parser/Serializer | Native TOML parser/serializer in `OmniCore` (`OmniConfig.swift`) supporting `[borders]`, `[dwindle]`, `[rules]`, `[[hotkeys]]` | M3 | ORIGINAL_REQUEST R3 |
| 6 | Config Hot-Reload Watcher | `ConfigWatcher` with `DispatchSourceFileSystemObject` for debounced live reload | M3 | ORIGINAL_REQUEST R3 |
| 7 | SkyLight SPI Hotkey Bindings | Bind `_SLSEventTapCreate`, `_SLSSetEventTapTimeout`, `_SLSSetGlobalHotKeyOperatingMode` | M4 | ORIGINAL_REQUEST R4 |
| 8 | SkyLight Hotkey Engine Core | `SkyLightHotkeyEngine` with `.cgSessionEventTap`, runloop modes, 0 timeout, auto-recovery | M4 | ORIGINAL_REQUEST R4 |
| 9 | Hardware Downscaling Transforms | `setTile(wid:targetBounds:physicalSize:)` in `WindowTransactionContext`, `SLSTransactionSetWindowTransform`, scale calculation & clamping | M5 | ORIGINAL_REQUEST R5 |
| 10 | Hardware Transform Integration | Integrate into `LiveWindowManager.applyPhysicalFrame` and `CompositorAnimationLoop.step` | M5 | ORIGINAL_REQUEST R5 |
| 11 | UNIX Domain Socket Server | Runtime server at `~/.config/omniblack/omniblack.sock`, JSON-RPC protocol | M6 | ORIGINAL_REQUEST R6 |
| 12 | CLI msg Subcommand | `omniblackd msg <command>` client executing control operations | M6 | ORIGINAL_REQUEST R6 |
| 13 | Swift 6 Concurrency & Full Verification | Swift 6 strict concurrency zero warnings, all test suites passing (267/267 tests across 21 suites) | M7 | ORIGINAL_REQUEST R7 |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M1 | Tabbed Containers in Dwindle BSP & Live WM | `DwindleNode`, `DwindleTree`, `DwindleLayoutEngine`, `LiveWindowManager` | None | DONE |
| M2 | Strict Single-Border Enforcement | `HardwareBorderManager`, `HardwareBorderWindow` | M1 | DONE |
| M3 | Declarative TOML Config & Hot-Reloading | `OmniConfig.swift`, `ConfigWatcher.swift` | None | DONE |
| M4 | Restricted SkyLight Hotkey Engine | `OmniBridge`, `SkyLightHotkeyEngine.swift` | None | DONE |
| M5 | WindowServer Hardware Downscaling Transforms | `WindowTransactionContext`, `LiveWindowManager`, `CompositorAnimationLoop` | M1 | DONE |
| M6 | Runtime IPC Control Socket & CLI msg | `OmniIPCServer`, `omniblackd msg` | M1, M3 | DONE |
| M7 | Swift 6 Concurrency & Full Verification | 462/462 tests pass, 40 suites, 0 warnings, release build | M1–M6 | DONE |


## Code Layout
- `Sources/OmniCore/Layout/DwindleTree.swift`: Tree data structure and tabbed container operations
- `Sources/OmniCore/Layout/DwindleLayoutEngine.swift`: Solves layout geometry and tab bounding boxes
- `Sources/OmniCore/WindowServer/LiveWindowManager.swift`: Live window tracking, Z-order transactions, layout application
- `Sources/OmniUI/HardwareBorderManager.swift`: Strict single border lifecycle and focus tracking
- `Sources/OmniCore/Config/OmniConfig.swift`: TOML parser/serializer and configuration models
- `Sources/OmniCore/Config/ConfigWatcher.swift`: Filesystem watcher for live config reload
- `Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniBridge/OmniBridge.c`: Private SkyLight SPI declarations and bindings
- `Sources/OmniCore/Input/SkyLightHotkeyEngine.swift`: Event tap hotkey interception and auto-recovery
- `Sources/OmniCore/Compositor/WindowTransactionContext.swift`: Hardware affine scaling transforms and transactions
- `Sources/OmniCore/IPC/OmniControlSocket.swift`: UNIX domain socket JSON-RPC server and client
- `Sources/omniblackd/main.swift`: Daemon entrypoint, socket integration, CLI `msg` subcommand
- `Tests/OmniCoreTests/`: Comprehensive test suites verifying all components
