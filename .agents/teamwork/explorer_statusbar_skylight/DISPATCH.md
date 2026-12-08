# Task Assignment: Explorer 1 (SkyLight & WindowServer Menu Bar SPIs)

## Mission
Investigate and reverse engineer SkyLight and WindowServer private and restricted SPIs for menu bar ownership, status item registration, window levels, transaction batching, and compositor boundary properties.

## Authoritative User Request
Path: `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md` (read this file first!)

## Scope & Deliverables
Analyze macOS 27.2 (Darwin 27.2 arm64e) system libraries, specifically:
- `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight`
- CoreGraphics / WindowServer symbols
- Private & restricted CGS/SLS APIs: `SLSGetMenuBarOwnerPort`, `SLSSetMenuBarOwnerPort`, `CGSMenuBarWindow`, `SLSRegisterStatusItem`, `SLSSetStatusItem*`, `SLSTransaction`, `kCGStatusWindowLevel`
- Restricted Mach bootstrap check-in endpoints (e.g. `com.apple.dock.server` or WindowServer equivalents) vs private SkyLight SPIs.
- Categorize SPIs according to OmniBlack API Hierarchy: Restricted (1st choice) > Private (2nd choice) > Public (avoid).

Write your comprehensive findings and evidence report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/analysis.md`
and write your handoff report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/handoff.md`

## 2026-09-26T00:20:36Z
You are Explorer 1 (identity: explorer_statusbar_skylight).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight
Read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md and /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/DISPATCH.md before starting work.

Your task is:
Fully reverse engineer SkyLight and WindowServer private and restricted SPIs for menu bar ownership, status item registration, and window management on macOS 27.2 (Darwin 27.2 arm64e).
Specifically:
1. Examine /System/Library/PrivateFrameworks/SkyLight.framework/SkyLight and CoreGraphics / WindowServer libraries using nm, otool, strings, class-dump, Ghidra (headless if available), or runtime inspection scripts.
2. Identify and document exact signatures, symbol names, parameter types, and semantics for:
   - SLSGetMenuBarOwnerPort, SLSSetMenuBarOwnerPort, SLSGetMenuBarOwnerProcess, SLSSetMenuBarOwnerProcess
   - CGSMenuBarWindow, SLSNewWindow, SLSSetWindowLevel, kCGStatusWindowLevel (and exact numeric value)
   - SLSRegisterStatusItem, SLSSetStatusItem*, SLSUnregisterStatusItem, SLSGetStatusItem*
   - WindowServer transaction batching (SLSTransaction, SLSDisableUpdate, SLSEnableUpdate)
   - Compositor boundary properties, surface tags, window attributes
3. Map restricted bootstrap check-in endpoints (e.g. com.apple.dock.server, com.apple.windowserver.active, etc.) vs private SkyLight SPIs. Apply OmniBlack API hierarchy priority (Restricted 1st > Private 2nd > Public avoid).
4. Write your comprehensive technical analysis to /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/analysis.md and write your final handoff report to /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_skylight/handoff.md.

Update your progress in progress.md as you work. When finished, send a message to parent with your handoff summary.
