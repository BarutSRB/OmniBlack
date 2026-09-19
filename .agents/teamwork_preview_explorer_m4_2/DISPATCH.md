# Task Assignment: explorer_m4_2

## Identity
- Archetype: teamwork_preview_explorer
- Role: Event Ingestion & Atomic 120Hz Transaction Pipeline Specialist
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/
- Project Root: /Users/barut/OmniBlack

## Authoritative User Request
Read `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z) and `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md`.

## 2026-09-18T12:10:17Z
<USER_REQUEST>
You are teamwork_preview_explorer_m4_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/DISPATCH.md
Read the prior survey findings in:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md

Your Mission — Milestone 4 Exploration (Requirement R1: Event Ingestion & Atomic 120Hz Transaction Pipeline):
1. Inspect Sources/OmniCore/CompositorAnimationLoop.swift, Sources/OmniCore/HyprlandPhysicsEngine.swift, and Sources/OmniCore/WindowTransactionContext.swift.
2. Design the live event listening architecture:
   - NSWorkspace notifications: didActivateApplicationNotification, didLaunchApplicationNotification, didTerminateApplicationNotification, didHideApplicationNotification, didUnhideApplicationNotification.
   - AXObserver registration per application for kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification.
   - Display reconfigurations: NSApplication.didChangeScreenParametersNotification and CGDisplayRegisterReconfigurationCallback.
   - Global event tap / keyboard shortcuts for window focus navigation (cmd+alt+h/j/k/l) and window swap.
3. Design the atomic 120Hz transaction pipeline:
   - How CompositorAnimationLoop steps physics springs on display link ticks.
   - How target frames computed by DwindleLayoutEngine are fed to HyprlandPhysicsEngine.animateWindow.
   - How active physics frames are batched into WindowTransactionContext.setLockedBounds and committed via OmniBridge_TransactionCommit(SLSTransactionCommit) in a single VBlank render pass.
4. Ensure Swift 6 strict concurrency, thread safety between background event callbacks and main actor/compositor loop, and zero frame tearing.
5. Write your concrete plan and recipes to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/events_and_transactions_plan.md and handoff.md.
Then send a message to parent with the summary and path.
</USER_REQUEST>

## 2026-09-19T03:11:01Z
<USER_REQUEST>
You are teamwork_preview_explorer_m4_2. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R4), and /Users/barut/OmniBlack/AGENTS.md.

Explore the architecture for SkyLightHotkeyEngine in OmniCore:
1. Inspect existing input or event tap handling in Sources/OmniCore/ and Sources/omniblackd/.
2. Design SkyLightHotkeyEngine in Sources/OmniCore/ (e.g. Sources/OmniCore/SkyLightHotkeyEngine.swift):
   - Setting global hotkey operating mode via _SLSSetGlobalHotKeyOperatingMode(0) (kOmniGlobalHotKeyEnable = 0).
   - Event tap creation at .cgSessionEventTap location with .defaultTap / .headInsert.
   - Event mask: keyDown (and flagsChanged if needed for modifiers).
   - Integrating CFRunLoopSource into CFRunLoopGetMain() or target runloop for both .commonModes and kCFRunLoopDefaultMode.
   - Setting tap timeout to 0 via _SLSSetEventTapTimeout(tap, 0) to make it immune to app beachballs and kCGEventTapDisabledByTimeout.
   - Auto-recovery callback: when event type is kCGEventTapDisabledByTimeout or kCGEventTapDisabledByUserInput, re-enable the tap via CGEventTapEnable(tap, true) and return nil to drop invalid dummy events.
3. Hotkey registration & dispatch: matching keycode and modifier flags (Cmd, Opt, Ctrl, Shift) against registered actions.
4. Swift 6 strict concurrency: thread-safety, @Sendable closures, nonisolated callbacks bridging to actor/main actor safely.

Write your findings and architecture blueprint to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/handoff.md and notify me via send_message.
</USER_REQUEST>
