# Progress: ControlCenter & Status Item IPC Investigation

Last visited: 2026-09-26T00:32:00Z

- [x] Initialized workspace and briefing
- [x] Inspect binary locations, existence, and architectures (`ControlCenter.app`, `SystemUIServer`, `MenuBarAgent.app`, `AppKit`, `SkyLight`)
- [x] Reverse engineer AppKit client side: `_NSStatusBarRegistrationClient`, `NSStatusBar`, `NSStatusItem`, `NSStatusBarWindow`, `NSSceneStatusItem`, `NSCGSStatusItem`, `NSLocalStatusItem`
- [x] Reverse engineer server side: `MenuBarAgent.app` (`MenuBarCore`, `MenuBarClient`, `MenuBarClientCore`) and `ControlCenter.app`
- [x] Trace protocol interfaces: `NSStatusItemSceneClientSettings`, `NSStatusItemSceneHostSettings`, `NSStatusItemVariantSceneSettings`, `NSClientStatusItemVariantSceneSettings`
- [x] Trace action protocols: `NSStatusItemSendEventAction`, `NSStatusItemStartDragAction`, `NSStatusItemNavigateAction`, `NSStatusItemChangeVisibilityAction`, `NSStatusItemUpdateVariantAction`
- [x] Trace BSService and XPC interfaces: `MBMenuBarItemXPCServer`, `MBMenuBarItemXPCClient`, `MBControlCenterItemsXPCServer`, `MBControlCenterItemsXPCClient`, `MBSystemBannerXPCServer`
- [x] Trace SkyLight SPIs and WindowServer level: `kCGStatusWindowLevel` (25), `SLSSystemStatusBarNavigateFromWindow`, `SLSCopySystemStatusBarMetrics`, `SLSTransactionSetMenuBarOverrideStatusBarClipping`
- [x] Synthesize external compositor hosting/emulation strategy for OmniBlack
- [ ] Author `analysis.md`
- [ ] Author `handoff.md` and report to parent
