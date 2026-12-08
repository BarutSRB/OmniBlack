# Progress — Explorer 1 (explorer_statusbar_skylight)

Last visited: 2026-09-26T00:32:45Z

- [x] Initialized workspace, DISPATCH.md, BRIEFING.md, and progress.md
- [x] Inspected SkyLight binary and dynamic linker cache on macOS 27.2 (Darwin 27.2 arm64e)
- [x] Reverse engineered Menu Bar Ownership SPIs (`getMenuBarOwnerProcessRec`, `_LSCopyFrontUIApplication`, `_XRegisterMenuBarAgent`, `SLSMenuBarAgentManager`, `SLSSetMenuBars`, `SLSTransactionSetMenuBars`, `SLSGetProcessMenuBarWindowList`, `SLSGetMenuBar`, `SLSSetMenuBarCompanionWindow`, `SLSTransactionSetMenuBarCompanionWindow`)
- [x] Reverse engineered Status Item Registration & Management SPIs (`SLSTransactionSystemStatusBarRegisterSortedWindow`, `SLSTransactionSystemStatusBarRegisterReplicantWindow`, `SLSTransactionSystemStatusBarUnregisterWindow`, `SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions`, `SLSTransactionSystemStatusBarSetDropPriority`, `SLSTransactionSystemStatusBarSetOverflowSpecifierPriority`, `SLSSystemStatusBarGetWindowPreferredPosition`, `SLSCopySystemStatusBarMetrics`) and discovered entitlement gating (`com.apple.private.skylight.statusbar`)
- [x] Reverse engineered Window Management, Window Levels (`kCGStatusWindowLevel` = 25 verified live, `kCGMainMenuWindowLevel` = 24, `kCGDockWindowLevel` = 20), full 64-bit Window Tag table (`kCGSOnAllWorkspacesTagBit` = 0x800, `kCGSSuperStickyTagBit` = 0x100000000000, `kSLSMenuBarTagBit` = 0x400000000000, `kCGSMergesWithMenuBar` = 0x800000000000), and Surface SPIs
- [x] Reverse engineered Transaction Batching (`SLSTransactionCreate`, `SLSTransactionCommit`, `SLSTransactionCommitUsingMethod`, `SLSDisableUpdate`, `SLSReenableUpdate`, `SLSDisableDisableUpdate`)
- [x] Mapped Restricted Mach Bootstrap Endpoints (`com.apple.windowserver.active`, `com.apple.windowserver`, `com.apple.dock.server`, `com.apple.dock.spaces`) vs Private SPIs according to OmniBlack API hierarchy priority
- [x] Verified SPI behaviors with live compiling C / Swift probes
- [x] Compiled comprehensive `analysis.md` (/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/analysis.md)
- [x] Compiled final 5-component `handoff.md` (/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/handoff.md)
- [x] Ready to notify parent agent
