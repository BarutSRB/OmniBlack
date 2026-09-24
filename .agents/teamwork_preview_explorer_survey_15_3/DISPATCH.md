## 2026-09-23T14:02:46Z

Perform a technical survey and implementation reconnaissance of:
1. R6: Hardware Window Snapshotting & Visual Ghosting:
   - Inspect current window capture in Sources/OmniCore/ (e.g. DaemonOverviewController.swift or wherever CGWindowListCreateImageFromArray is called).
   - Investigate replacing public capture with SLSHWCaptureWindowListInRect / SLSCaptureWindowsContentsToRectWithOptions writing to owned IOSurfaceRef.
   - Design close-on-quit ghost animations, resize transitions, and live Overview thumbnail generation using IOSurface.
2. R7: Shell Surfaces, Exclusive Struts & Layer Abstraction:
   - Inspect layer-shell and border windows in Sources/OmniUI/HardwareBorderWindow.swift, LiveWindowManager.swift, DwindleLayoutEngine.swift, NiriLayoutEngine.swift.
   - Generalize exclusive zones per side fed by SLSGetDisplayMenubarHeight and declared layer surfaces, publishing reserved screen real estate via SLSSetDockRectWithReason.
3. R9: Power, Idle, and Session Management:
   - Investigate session lock delegation via loginwindow SACLockScreenImmediate: with com.apple.screenIsLocked/Unlocked state tracking.
   - Investigate idle detection via SLSSecondsSinceLastInputEvent.
   - Investigate keep-awake assertions via IOPMAssertionCreateWithName.
   - Investigate DPMS via DisplayServicesSetPowerMode / SLSDisplayManagerRequestDisplaysIdle.
   - Investigate bindable sleep via IOPMSleepSystem.
4. R10: Effect Parity & Server-Side Shading:
   - Inspect SLSTransactionSetWindowCornerRadius, SLSTransactionSetWindowContentBlurRadius, SLSSetWindowShadowAndRimParameters, and SLSSetWindowListBrightness within atomic transactions.
   - Address foreign-window ownership contracts at runtime with fallback to overlay rims.
