## 2026-09-23T14:02:46Z
Perform a technical survey and implementation reconnaissance of:
1. R4: Event Tap Extension & Chord Engine:
   - Inspect Sources/OmniCore/SkyLightHotkeyEngine.swift and Sources/OmniBridge/OmniBridge.c for _SLSEventTapCreate.
   - Determine how to expand tap mask to capture keyUp (11) and flagsChanged (12).
   - Design release, repeat, and long-press bindings, modifier tracking, multi-key chord dispatch, and event suppression for intercepted keystrokes (preventing swallowed keys reaching apps).
2. R5: Multi-Monitor Display Persistence & Arrangement:
   - Inspect display management in Sources/OmniCore/ (e.g. DisplayManager, DisplayConfiguration, etc.).
   - Investigate display identity matching across reconnects (UUID + EDID make/model/serial).
   - Investigate persistence using CGXSaveDisplayConfiguration / CGXRestoreDisplayConfiguration.
   - Investigate multi-monitor arrangement via restricted SLSBeginDisplayConfiguration, SLSConfigureDisplayOrigin, and SLSCompleteDisplayConfiguration.
3. R8: Server-Side Focus-Follows-Mouse & Pointer Warp:
   - Inspect focus tracking in LiveWindowManager.swift and OmniBridge.c.
   - Investigate server-side mouse focus tracking via SLSSetMouseFocusWindow and SLSTakeMouseFocusTracking (mouse-focus-thief entitlement).
   - Investigate instant cursor warping on focus change via SLSWarpCursorPosition.
