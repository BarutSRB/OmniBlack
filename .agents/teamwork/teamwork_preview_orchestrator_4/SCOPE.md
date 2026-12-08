# Scope: macOS WindowManager Subsystems Reverse Engineering & Re-implementation

## Architecture
OmniBlack reverse engineering and clean-room re-implementation architecture for macOS WindowManager subsystems:
- **Tripartite Daemon Topology**:
  - `WindowManager.app` (`com.apple.WindowManager.agent`, PID 636): Layout server, hosts BoardServices domain `com.apple.windowmanager`, `AdminXPCListener`, Stage Manager state machine, and macOS 15 native tiling coordinator (`WindowManager.shared`).
  - `Dock.app` (`com.apple.Dock.agent`, PID 646): UI shell and presenter, hosts `com.apple.dock.server` MIG subsystem (96500–96551), Expose coordinator, and Stage Manager strip presentation.
  - `WindowServer` (PID 414): Core compositor, manages `SkyLight.framework` transaction pipeline (MIG subsystem 30000, opcodes 0x01–0x8E), dirty regions, display links, and hardware backing surfaces.
- **Wire Protocols & Data Contracts**:
  - `WindowManagement.framework`: Objective-C transaction engine (`WMWindowTransaction`), 31 transaction actions (`WMWindowTransactionAction`), 21 window property snapshot bitmask flags (`WMWindowPropertySnapshot._validProperties`), 20 tiling positions (`WMWindowTilingPosition`), and BoardServices connection abstractions.
  - `WindowManager.framework`: Swift 6 coordinator, `AgentXPCProxyServerInterface` (53 methods), `AgentXPCProxyClientInterface` (12 callbacks), `WindowManagerTilingPositionRequest` (21 discrete cases).
  - `com.apple.dock.server`: 52 Mach MIG routines, exact byte layouts, complex message descriptors, OOL memory transfer, and server push notifications (ID 97008 / `0x17af0`).
  - `SLSTransaction`: Append-only LEB128 packed byte stream, 48-byte matrix transforms, resting transform invariant $T(-fx, -fy) \neq \mathbf{I}$, and CAFenceHandle synchronization.
- **Clean-Room Re-implementation Boundary**:
  - OmniBlack operates strictly from an **External Compositor Boundary** without in-process application injection, swizzling, or memory patching.
  - Adheres strictly to **Restricted (1st) > Private (2nd) > Public (Avoid)** API Selection Hierarchy.

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | Delta_01_WindowServer_Opcodes | Expand docs/01_windowserver/ with opcodes 0x0B–0x24, 0x69, 0x86, 0x88, 0x8C, 0x8E, window tags (kCGSWindowTagStageManagerExclude, kCGSWindowTagTilingSnapPreview), and transaction lifecycle | M1 | ORIGINAL_REQUEST §R1 |
| 2 | Delta_02_MachIPC_DockServer_MIG | Expand docs/02_mach_ipc/ with complete 52-routine MIG catalog for com.apple.dock.server (offsets, byte sizes, complex descriptors, OOL memory, port passing, 96519 registration & 97008 push) | M1 | ORIGINAL_REQUEST §R1, §R3 |
| 3 | Delta_Spaces_Parity_Correction | Update docs/macosspacesrev/ and docs/COMPONENT_PARITY_MAP.md correcting CGS space symbol availability (re-exported via CoreGraphics / SkyLight; entitlement barrier vs symbol removal) | M1 | ORIGINAL_REQUEST §R1 |
| 4 | WM_05_Subsystem_Architecture | Establish docs/05_windowmanager/ module: architecture, daemon topology (WindowManager.app PID 636, Dock.app, WindowServer), and BoardServices connection com.apple.windowmanager | M2 | ORIGINAL_REQUEST §R2 |
| 5 | WM_05_Class_Hierarchy_Protocols | Document Objective-C & Swift class hierarchies: WindowManagement.framework (WMStage, WMClientWindowManager, WMWindowTransaction, WMWindowPropertySnapshot), WindowManager.framework (WindowManager.shared, SystemGestureManager, ExposeCoordinator), and XPC protocols (AgentXPCProxyServerInterface 53 methods, AgentXPCProxyClientInterface 12 callbacks) | M2 | ORIGINAL_REQUEST §R2 |
| 6 | WM_05_StageManager_Internals | Reverse engineer Stage Manager internals: stage sets, strip management, transition physics, layout state, and _WMSpringAnimationSettings | M2 | ORIGINAL_REQUEST §R2 |
| 7 | WM_05_Native_Tiling_Engine | Document macOS 15 native window tiling: 21 discrete tiling cases (WindowManagerTilingPositionRequest.Position), WMWindowTilingPosition (20 enums), synchronous entry point synchronouslyTileWindow, and keyboard shortcuts | M2 | ORIGINAL_REQUEST §R2 |
| 8 | WM_05_Entitlements_Security | Catalog all required entitlements (com.apple.private.skylight.windowmanager, com.apple.private.dock.spaces, com.apple.private.windowmanager, com.apple.private.skylight.universal-owner) and connection flag bits (25 and 26) | M2 | ORIGINAL_REQUEST §R2 |
| 9 | Headers_OmniBridge_Fix_Opcodes | Fix opcode collision in Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h (set brightness to 0x19, add opcodes 0x0B–0x24, 0x69, 0x86, 0x88, 0x8C, 0x8E) | M3 | ORIGINAL_REQUEST §R4 |
| 10 | Headers_OmniBridge_DockMIG_Structs | Add complete C typed message structures for all 52 com.apple.dock.server routines and reply layouts in Sources/OmniBridge/include/OmniBridge_MachMIG.h | M3 | ORIGINAL_REQUEST §R4 |
| 11 | Headers_OmniBridge_ZeroStub_Remediation | Remediate OmniBridge.c:1859-1872 demuxer to return properly sized typed replies and appropriate MIG error codes instead of blanket dummy KERN_SUCCESS simple replies | M3 | ORIGINAL_REQUEST §R4 |
| 12 | Headers_WindowManager_SPI_Bindings | Author modular C header and Swift bridging definitions in Sources/OmniBridge/include/OmniBridge_WindowManager.h and Sources/OmniBridge/include/OmniBridge_WindowManagement.h exporting discovered types (WMWindowTransactionAction, WMWindowPropertySnapshot, WMWindowTilingPosition, AgentXPCProxyServerInterface) | M3 | ORIGINAL_REQUEST §R4 |
| 13 | CleanRoom_Compositor_Blueprint | Author clean-room architectural blueprint and re-implementation guide adhering to Restricted/Private API priority hierarchy and external compositor boundary | M4 | ORIGINAL_REQUEST §R5 |
| 14 | Verification_DualTrack_Audit | Verify compilation (clang -fsyntax-only, swift build, swift test), run independent Reviewers and Challengers, and obtain Forensic Integrity Audit clearance | M5 | ORIGINAL_REQUEST §Acceptance Criteria |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| 1 | Delta_Docs_Expansion | Features 1, 2, 3: Expand docs/01_windowserver/, docs/02_mach_ipc/, docs/macosspacesrev/, docs/COMPONENT_PARITY_MAP.md | none | DONE |
| 2 | WindowManager_Documentation_Module | Features 4, 5, 6, 7, 8: Establish docs/05_windowmanager/ (9 dedicated documents) | none | DONE |
| 3 | Headers_And_Code_Remediation | Features 9, 10, 11, 12: Fix opcode collisions, add complete MIG structs, remediate Zero Stub in OmniBridge.c, author WindowManager C/Swift headers | M1, M2 | DONE |
| 4 | CleanRoom_Blueprint_And_Roadmap | Feature 13: Clean-room architectural blueprint and re-implementation guide (docs/05_windowmanager/08_CLEAN_ROOM_BLUEPRINT.md) | M2, M3 | DONE |
| 5 | Review_Challenge_And_Forensic_Audit | Feature 14: Reviewers, Challengers, and Forensic Integrity Auditor gate check (Gate 2 Passed) | M1, M2, M3, M4 | DONE |

## Interface Contracts
### WindowManager ↔ Dock ↔ WindowServer
- Mach bootstrap check-in: `com.apple.dock.server` (MIG subsystem 96500)
- BoardServices endpoint: `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`
- Connection privileges: connection flag bit 25 (`universal-owner`), bit 26 (`windowmanager`)
- Transaction batching: `SLSTransactionCommitAsync` (30429), `SLSTransactionCommitSync` (30430)
- Wire representation: 48-byte affine transform matrices, LEB128 packed int64, 16-byte UUIDs, resting transform invariant $T(-fx, -fy) \neq \mathbf{I}$.
