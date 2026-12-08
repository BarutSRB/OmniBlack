# BRIEFING — 2026-09-26T00:32:00Z

## Mission
Reverse engineer SkyLight and WindowServer private and restricted SPIs for menu bar ownership, status item registration, and window management on macOS 27.2.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse engineer, system investigator, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight
- Original parent: 10b3b78d-dc89-4634-b068-3411e74386a9
- Milestone: Reverse engineer SkyLight and WindowServer private and restricted SPIs for menu bar ownership, status item registration, and window management

## 🔒 Key Constraints
- Read-only investigation — do NOT modify production code or implement features
- OmniBlack API Selection Hierarchy: Restricted (1st choice) > Private (2nd choice) > Public (avoid)
- External Compositor Boundary: Maintain out-of-process architecture; no in-process injection or swizzling
- Zero Stub Policy: Exact signatures, types, semantics

## Current Parent
- Conversation ID: 10b3b78d-dc89-4634-b068-3411e74386a9
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`
  - `/System/Library/PrivateFrameworks/SkyLight.framework` (34,555 symbols, export trie, 745 MIG routines)
  - `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`
  - `/System/Library/Frameworks/AppKit.framework` (NSStatusItem, NSStatusBarWindow)
  - `/System/Library/CoreServices/Dock.app`
  - `/System/Library/CoreServices/ControlCenter.app`
- **Key findings**:
  - Menu Bar Ownership: Tracked via `getMenuBarOwnerProcessRec` -> `_LSCopyFrontUIApplication`. Menu bar agent registered via restricted MIG `_XRegisterMenuBarAgent` (entitlement: `com.apple.private.skylight.menu-bar-manager`), exposed in Swift as `SLSMenuBarAgentManager.activate(_:providesMenuBarImages:)`. Menu bar window acquired via `SLSGetMenuBar` / `SLSGetProcessMenuBarWindowList` and customized via `SLSTransactionSetMenuBars` / `SLSTransactionSetMenuBarCompanionWindow`.
  - Status Item Registration: Legacy C APIs (`SLSSystemStatusBarRegisterWindow`) are stubbed no-ops (`ret`). Modern macOS uses atomic transaction SPIs: `SLSTransactionSystemStatusBarRegisterSortedWindow` (opcode 0x3a), `RegisterReplicantWindow` (0x3b), `UnregisterWindow` (0x3c), `SetDropPriority` (0x3e), `SetOverflowSpecifierPriority` (0x87), `SetSelectedContentFrameWithOptions` (0x3d), gated by entitlement `com.apple.private.skylight.statusbar`.
  - Window Levels: `kCGStatusWindowLevel` = 25 (0x19), `kCGMainMenuWindowLevel` = 24 (0x18), `kCGDockWindowLevel` = 20 (0x14).
  - Window Tags: Full 64-bit mask reverse engineered. `kCGSOnAllWorkspacesTagBit` = 0x800, `kCGSSuperStickyTagBit` = 0x100000000000, `kSLSMenuBarTagBit` = 0x400000000000, `kCGSMergesWithMenuBar` = 0x800000000000.
  - Transactions: `SLSTransactionCreate(cid)` -> `SLSTransactionCommit(tx, flags)` with synchronous/asynchronous MIG dispatch (`_XTransactionCommitAsync`/`_XTransactionCommitSync`). `SLSDisableUpdate(cid)` / `SLSReenableUpdate(cid)` freeze updates.
  - Restricted Mach Endpoints: `com.apple.windowserver.active`, `com.apple.dock.server`, `com.apple.dock.spaces`.
- **Unexplored areas**: None; all task requirements fully reverse-engineered and verified.

## Key Decisions Made
- Reconciled prompt requested symbol names with live Darwin 27.2 reality (demonstrating why legacy CGS names were superseded by SLSTransaction / SLSMenuBarAgentManager / MIG routines).
- Validated all SPI signatures live using compiling C and Swift probe harnesses.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/analysis.md` — Comprehensive reverse engineering technical report
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/handoff.md` — 5-Component handoff report
