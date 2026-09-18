# Useful SkyLight capabilities OmniWM does not use

September 13, 2026; installed macOS 27.0 build 26A428. All named shortlist APIs are present in the installed export inventory and absent from current OmniWM source. This includes older unused APIs, not only recent additions.

**Start with inactive-window dimming for a new feature.** For a smaller geometry improvement, investigate replacing the workspace bar's fixed menu-height fallback. No application changes were made; the suggestions are candidates, not verified fixes or measured speedups.

| Priority | Idea | What it gives the user | API | Confidence |
|---|---|---|---|---|
| 1 | Dim inactive windows | Keep the selected window at normal brightness while other windows become darker. | `SLSSetWindowListBrightness` | Implemented in Paneru; not exercised on this Mac. |
| 2 | Use actual menu-bar dimensions | Let the workspace bar use macOS's reported menu-bar height instead of a fixed fallback. | `SLSGetDisplayMenubarHeight`, `SLSGetMenuBarAutohideEnabled` | Concrete current-code opportunity; no reproduced visual defect. |
| 3 | Discover related dialogs | Find the Save dialog, sheet, or companion window belonging to a selected window, enabling dialog-aware navigation. | `SLSCopyAssociatedWindows` | Query tested locally; richer associations evidenced in reference projects. |
| 4 | Adjustable menu-bar transparency | Add an appearance setting for how transparent the macOS menu bar looks. | `SLSSetMenuBarInsetAndAlpha` | Implemented in ordinary yabai; needs current-system visual testing. |
| 5 | Keyboard actions on the window under the pointer | Point at a window and use a shortcut to float or move that window without selecting it first. | `SLSFindWindowAndOwner` | Implemented in other window managers; new command behavior needed. |
| 6 | Native application tabs in a picker | Explore showing tabs inside fullscreen Terminal, TextEdit, or Finder windows. | `SLSCopyAssociatedWindows` plus Accessibility | Experimental, app-specific; not universal tab support. |

## Evidence and limits

### 1. Inactive-window dimming

[Paneru's implementation](https://github.com/karinushka/paneru/blob/main/src/manager.rs) adjusts brightness for managed window IDs; its [focus handling](https://github.com/karinushka/paneru/blob/main/src/ecs/focus.rs) restores the focused window and dims the previous one. This changes brightness rather than transparency. OmniWM has no corresponding setting or symbol use.

Apply the effect on focus/setting changes, using existing authoritative focus state. Restore normal brightness when disabling the feature or exiting. Current binary inspection confirms finite per-window float values between -1 and 1 and batched array submission. Its count is consumed as a 32-bit value, so do not copy a third-party declaration blindly. No brightness-changing call was made.

### 2. Actual menu-bar dimensions

[WorkspaceBarGeometry.swift:151](/Users/barut/OmniWM/OmniWM/Sources/OmniWM/UI/WorkspaceBar/WorkspaceBarGeometry.swift:151) derives height from screen bounds and falls back to **28 points** when that difference is zero. [Yabai's display code](https://github.com/asmvik/yabai/blob/master/src/display_manager.c) uses the height query on Apple Silicon.

Validate auto-hide, display scaling, and notched/external screens before changing the fallback. Height and currently reserved screen space are different facts; retain OmniWM's intended auto-hide/notch policy. Sample on configuration changes, not animation frames. The neighboring `SLSGetRevealedMenuBarBounds` API is explicitly reported broken on Apple Silicon in that reference.

### 3. Related dialogs

[Yabai's event handling](https://github.com/koekeishiya/yabai/blob/master/src/event_loop.c) discovers associated windows and checks for sheets/drawers. OmniWM's [existing focus continuity](/Users/barut/OmniWM/OmniWM/Sources/OmniWM/Core/Controller/AXEventHandler+FocusContinuity.swift:8) maps an already-known child to its parent; it does not enumerate associations from a selected parent.

A read-only local query sampled 12 visible level-zero windows: all returned valid arrays, each containing one window. This proves basic callability on this machine, not a current-build dialog reproduction. Dialog detection should be driven by relevant lifecycle state; preserve immediate exact-window keyboard focus without adding a query to every navigation.

### 4. Menu-bar transparency

[Yabai's setter](https://github.com/asmvik/yabai/blob/master/src/window_manager.c) calls this directly from the main application. This differs from OmniWM's Hidden Bar, which hides selected status items.

Check Space/display changes, fullscreen, Mission Control, Hidden Bar interaction, and restoration on disable/exit. This is an optional appearance feature with no claimed performance gain.

### 5. Pointer-targeted keyboard actions

[Yabai's point lookup](https://github.com/asmvik/yabai/blob/master/src/window_manager.c) obtains the window at a screen coordinate and filters its own overlays. The proposed payoff is an on-demand keyboard/command target.

OmniWM already reads exact window IDs from [mouse-event metadata](/Users/barut/OmniWM/OmniWM/Sources/OmniWM/Core/Controller/MouseEventHandler+EventTaps.swift:254). Adding a WindowServer query to that existing path is not an established speedup. Before adding commands, verify overlapping windows, overlays, menus, coordinates, and managed-window eligibility.

### 6. Fullscreen native application tabs

[AltTab's local experiment notes](/Users/barut/OmniWM/Refrences/alt-tab-macos/src/experimentations/TabbedWindowDetection.swift:156) record finding a separate fullscreen toolbar through the association query, then reading its tab group through Accessibility. They report Terminal/TextEdit/Finder success, but explicitly say the feature was not integrated into AltTab.

This only supports an experiment for visible, compatible fullscreen windows. It requires additional AX reads and ownership checks, and is separate from OmniWM's Niri/Dwindle tab groups. No fullscreen-toolbar association was verified in the local probe.

## Candidates not promoted

- Corner setters: no demonstrated permission/ownership contract for arbitrary app windows. At most an experiment on OmniWM-owned surfaces.
- `SLSCopySpecifiedWindowPath`: current code synchronizes transactions before readback; no established benefit over accepted deferred corner sampling.
- Private snapshot capture: OmniWM already has ScreenCaptureKit Overview thumbnails; no measured advantage from replacing it.
- Genlock, direct-touch, and display-reconfiguration exports: no established ordinary tiling/trackpad performance benefit or usable integration contract.
- Native Space create/switch/reorder: reference implementations involve Dock-owned state and injected scripting additions; exported names alone do not establish drop-in control.
- Alternate transaction commit modes: no measured gain; preserve accepted focus, motion, packing, and border behavior.

No product edits, builds, tests, or mutating private API probes were performed. Only the associated-window query was invoked in a separate read-only process. The running OmniWM application was not replaced or signaled. Existing dirty work was preserved.
