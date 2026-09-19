# Task Assignment: explorer_m4_1

## Identity
- Archetype: teamwork_preview_explorer
- Role: Live Window Discovery, Filtering Matrix & Dwindle Tree Integration Specialist
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/
- Project Root: /Users/barut/OmniBlack

## Authoritative User Request
Read `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z) and `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md`.

## Mission
Analyze Requirement R1 (Daemon Tiling Loop & Live Window Management) specifically focusing on:
1. Inspect `Sources/OmniCore/DwindleLayoutEngine.swift`, `Sources/OmniCore/DwindleTree.swift`, and `Sources/OmniCore/WindowTransactionContext.swift`.
2. Design the live window enumeration via `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` and the 6-layer filtering matrix (layer == 0, pid != getpid(), system daemon blacklist, geometry >= 100x100 and alpha >= 0.1, bundle ID exclusions, AXSubrole dialogs).
3. Design a testable `LiveWindowManager` / `WindowManagerCoordinator` actor/class in `Sources/OmniCore/` that maintains active window tracking, maps displays to workspaces, inserts manageable windows into `DwindleLayoutEngine`, and calculates layout rects.
4. Verify Swift 6 strict concurrency compliance and coordinate system normalization (Quartz display coordinates, top-left origin).
5. Write your concrete plan and recipes to `discovery_and_filtering_plan.md` and `handoff.md`.

## 2026-09-18T12:10:17Z
You are teamwork_preview_explorer_m4_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/DISPATCH.md
Read the prior survey findings in:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md

Your Mission — Milestone 4 Exploration (Requirement R1: Live Window Discovery, Filtering Matrix & Dwindle Tree Integration):
1. Inspect Sources/OmniCore/DwindleLayoutEngine.swift, Sources/OmniCore/DwindleTree.swift, and Sources/OmniCore/WindowTransactionContext.swift.
2. Design live window discovery via CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID).
3. Design the strict 6-layer filtering matrix:
   - Layer 1: Window Level Check (layer == 0 for normal windows).
   - Layer 2: Self-PID Exclusion (ownerPID != getpid()).
   - Layer 3: System Agent Blacklist (Window Server, Dock, SystemUIServer, ControlCenter, NotificationCenter, Spotlight, Wallpaper, TextInputMenuAgent, loginwindow, AirPlay, talagent, ShortcutsEvents).
   - Layer 4: Geometry & Alpha Sanity (w >= 100, h >= 100, alpha >= 0.1).
   - Layer 5: Bundle ID Exclusions (System Settings, Archive Utility, Keychain, 1Password -> floating).
   - Layer 6: Accessibility AXSubrole Inspection (dialogs / sheets -> floating).
4. Design a LiveWindowManager (or WindowManagerCoordinator) in Sources/OmniCore/ to track managed windows across workspaces, map displays to usable tiling areas (Quartz coordinates, top-left origin), and insert windows into DwindleLayoutEngine.
5. Write your concrete plan and recipes to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/discovery_and_filtering_plan.md and handoff.md.
Then send a message to parent with the summary and path.


## 2026-09-19T03:11:01Z
Explore the SkyLight SPI bindings needed for Milestone M4 (Restricted & Private SkyLight Hotkey Engine):
1. Inspect Sources/OmniBridge/include/OmniBridge.h and Sources/OmniBridge/OmniBridge.c to see how private SkyLight SPIs and symbols are declared, loaded, and exposed.
2. Investigate the exact C signatures, parameter types, and calling conventions for:
   - _SLSEventTapCreate (or SLS/CGS equivalent private event tap creation)
   - _SLSSetEventTapTimeout
   - _SLSSetGlobalHotKeyOperatingMode (and constant kOmniGlobalHotKeyEnable = 0)
3. Check dynamic symbol resolution (dlsym from /System/Library/PrivateFrameworks/SkyLight.framework/SkyLight) vs compile-time linking.
4. Check how OmniBridge exposes these functions to Swift with strict nullability, Sendable compatibility, and zero stubs.
5. Provide precise C declarations, headers, implementation patterns, and exact function signatures for OmniBridge.

Write your findings and implementation blueprint to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/handoff.md and notify me via send_message.
