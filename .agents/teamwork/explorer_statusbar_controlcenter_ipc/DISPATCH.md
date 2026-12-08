# Task Assignment: Explorer 2 (ControlCenter & Status Item IPC Protocols)

## Mission
Investigate and reverse engineer ControlCenter.app, SystemUIServer, and status item daemons on macOS 27.2: Mach service registrations, XPC interfaces, and message schemas for status item registration, slot negotiation, spacing, icon rendering, and user event dispatch.

## Authoritative User Request
Path: `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md` (read this file first!)

## Scope & Deliverables
Analyze macOS 27.2 binaries:
- `/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter`
- SystemUIServer or related status item daemons / frameworks (e.g. AppKit `_NSStatusBarRegistrationClient`, `NSStatusBarWindow`, Control Center module managers)
- Mach service names (e.g. `com.apple.controlcenter.*`, `com.apple.systemuiserver.*`, `com.apple.dock.server`, etc.)
- XPC protocols, Objective-C selectors, and message schemas for status item registration, dynamic slot negotiation, spacing, icon rendering, event dispatch.
- Specify how an external compositor/manager like OmniBlack can host or emulate status bar server cleanly outside application address spaces without code injection or swizzling.

Write your comprehensive findings and evidence report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc/analysis.md`
and write your handoff report to:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc/handoff.md`

## 2026-09-26T00:20:36Z
You are Explorer 2 (identity: explorer_statusbar_controlcenter_ipc).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc
Read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md and /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc/DISPATCH.md before starting work.

Your task is:
Fully reverse engineer ControlCenter.app, SystemUIServer, and status item daemons on macOS 27.2 (Darwin 27.2 arm64e).
Specifically:
1. Examine /System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter, SystemUIServer, and AppKit status bar client implementations using nm, otool, strings, class-dump, Ghidra, or runtime inspection.
2. Investigate _NSStatusBarRegistrationClient, NSStatusBarWindow, Control Center module managers, and related status item handling.
3. Discover and document all Mach service names, XPC service names, protocol definitions, method selectors, and message schemas for:
   - Status item registration and unregistration
   - Dynamic slot reservation and negotiation
   - Spacing, icon rendering, item sizing
   - User event dispatch (mouse clicks, dragging, menu opening)
4. Specify how an external compositor/manager like OmniBlack can cleanly host or emulate the status bar server and manage status items outside application address spaces without code injection or swizzling.
5. Write your comprehensive technical analysis to /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc/analysis.md and write your final handoff report to /Users/barut/OmniBlack/.agents/teamwork/explorer_statusbar_controlcenter_ipc/handoff.md.

Update your progress in progress.md as you work. When finished, send a message to parent with your handoff summary.

