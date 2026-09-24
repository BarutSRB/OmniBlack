# Commander One PRO: requested 100×100

2026-09-23, installed Commander One PRO 3.17.2 (3996), PID 9068, exact window ID 906. Original external frame: x=2559, y=45, width=1259, height=1380 points. OmniWM was not running.

## Result

**100×100 native resize was not achieved.** Both tested external routes left the real window at 950×550. The prior modified-fixture result must not be presented as verified support for Commander One or arbitrary unmodified applications.

| Test | Submission result | Observed native size | Independent server size |
| --- | --- | --- | --- |
| Exact AX element, requested 100×100 | AX success | 950×550 | 950×550 after native transaction propagated |
| Universal-owner atomic shape 100×100 plus one-point movement | Claim success; transaction submitted | 950×550 | 950×550 |

The AX helper retrieved actual application window elements and matched their real CGWindowID through `_AXUIElementGetWindow`; it did not guess or broadcast accessibility tokens. The WindowServer test used the existing OmniBridge and rechecked the window's owning PID before mutation. A separate connection ran a fresh `SLSWindowQuery`. Submission success was not treated as geometry success.

Computer-use inspection showed the rendered Commander One window at the clamped size. There was no 100×100 native frame or corresponding redraw to verify. Server and application positions briefly differed while the move propagated; this was not interpreted as authoritative client resize.

## Why this did not repeat the modified-fixture test

A read-only LLDB attach failed before reading or changing application memory. Debugserver obtained the task port, then crashed at `ptrace(PT_ATTACHEXC, 9068)`. Static inspection confirmed the application's startup calls `ptrace(PT_DENY_ATTACH, 0, 0, 0)` through a dynamically resolved symbol. No further ptrace attachment was attempted. The application remained running; no application code, memory, or installed files were patched.

Consequently, the earlier AppKit receiver-policy bypass was **not applied to Commander One**. These results establish failure of the current unmodified external routes, not failure or success of a future modified OS receiver policy.

Read-only arm64 binary inspection identified startup `setMinSize:` values 950×530 in `TCXWindow.windowDidLoad` at unslid `0x1001c30a8`. The live resize response was 950×550, so the static startup value must not replace the observed result. The main window's class is `TCXWindowWithModalEmulation`; no frame setter override was found in the bounded method-table inspection. Its controller's `windowDidResize:` thunk did not contain a clamp. No declared AppleScript window-bounds interface was found.

## Restoration

The first combined size/position restoration encountered AppKit's screen-constraining and pending geometry behavior. Restoration then set the original position and size in separate operations and verified the actual final state. No sleep or timeout was used to declare success.

Final AX and independent WindowServer readback both equal **(2559, 45, 1259, 1380)**. Commander One remained running. Dock was restored after the universal-owner test; OmniWM remained stopped. No files or file selections were deliberately changed, and no application agent was installed.

Evidence: [AX request](ax-100.txt), [server attempt](server-attempt.json), [server transcript and Dock recovery](server-attempt-transcript.txt), [restored native frame](restored-native.txt), [restored server frame](restored-server.txt). The exact-window AX helper is retained as a cold research probe; it compiled with warnings treated as errors. No production source changed.
