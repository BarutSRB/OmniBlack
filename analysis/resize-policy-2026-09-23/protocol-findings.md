# WindowManagement native configure protocol, installed system, 2026-09-23

This agent performed read-only installed binary research, own-process object construction, and preparation of a narrowly scoped external test client. LLDB used a file target for TextEdit / WindowManager, without launch or attach. The final section records the parent agent's separately executed external disposable-fixture A/B experiment. No production-source edits, attachment to a live user application/server, or managed-app backend was made by this research slice.

## Confirmed protocol boundary

`WMXPCInterface` in WindowManagement.framework reports:

- Mach service: `com.apple.windowmanager.server`
- BS service domain: `com.apple.windowmanager`
- App service identifier: `com.apple.windowmanager.app-service`
- App endpoint: `BSServiceConnectionEndpoint` target `com.apple.windowmanager.server[501]`, service `com.apple.windowmanager.app-service`
- Service interface: server `WMXPCServerInterface`; client `WMXPCClientInterface`

This is an app-to-WindowManager-agent connection. `WMClientWindowManager._createBSConnection` creates a connection to that endpoint and exports the callback receiver. `performResizeWindowRequest:` belongs to the client interface, not the server interface. Knowing the system service name is not sufficient to send a native resize to an arbitrary app; the server owns the per-app callback proxy.

The complete `WMXPCServerInterface` found by runtime enumeration has transaction, bridged-operation, stage-query, desktop-click, and key/main proposal methods. It has no arbitrary native resize callback-forwarding entry. Do not describe `WMClientWindowManager.performResizeWindowRequest:` as an externally callable per-app service merely because it has an Objective-C selector.

## Resize payload and receiver

The complete `_WMClientResizeWindowRequest` initializer is:

`initWithRequestID:windowID:targetGeometry:springSettings:requiresResponse:`

Its five stored properties are requestID (NSString), windowID (NSString), targetGeometry (`_WMResizeTargetGeometry`), springSettings (`_WMSpringAnimationSettings`), and requiresResponse (BOOL). The target geometry exposes:

- frame, contentsGravity, disableScreenConstraining, geometryType, size
- `targetGeometryWithFrame:contentsGravity:disableScreenConstraining:`
- `targetGeometryWithSize:`

There is no ignore-minimum / force option in the current class or coder. The secure decoder at unslid `0x18ed9e65c` accepts geometryType 1 (frame) or 2 (size), and rejects other values. Both AppKit branches subsequently call `_confirmSize:force:` with false. `disableScreenConstraining` only changes the later screen constraint branch.

`construct.m` demonstrates the exact Objective-C ABI and constructs a frame geometry and request in an isolated command process. Requiring secure coding and decoding with the installed request class succeeds (584 bytes). The identifier is deliberately unconnected fixture text; no request was sent. This proves construction and codec compatibility only.

AppKit resolves request.windowID using `NSApplication._windowWithWindowIdentifier:`. An NSWindow exposes `_wmWindow`; `_WMWindow` owns the corresponding `windowIdentifier`. This identity is distinct from simply passing a CGWindowID string. Exact app mapping must be used before any eventual remote test.

`WMClientWindowManager.performResizeWindowRequest:` forwards to its delegate; `NSWMWindowCoordinator.clientWindowManager:performResizeWindowRequest:` dispatches to the main thread, resolves the NSWindow, and calls `_resizeFromWindowManagerWithTargetGeometry:springSettings:completion:`. The request completion may create `_WMClientResizeWindowResponseActionInfo` from requestID and send the response through a WM transaction. That is an ordering/correlation route worth preserving in a system-side implementation. Receiving a response alone must not stand in for checking resulting client geometry/redraw.

The sibling inbound `applyAgentPropertySnapshots:` path does not add a geometry override: `WMWindowAgentPropertySnapshot` contains tiling/occlusion/live-resize/snapshot-restoration information, no current frame or minimum-size setting. Its tiling state includes untiledFrame and normalizedSize for state restoration, not a generic replacement for the resize receiver.

## Separate privileged admin interface

WindowManager.framework's `WindowManager.AgentXPCProxyServerInterface` exposes `xpcTileWindow:completion:` plus layout-control, remote-transition, visibility, space, overlay, and Expose operations. Its full 52-method runtime dump did not expose a direct arbitrary native frame configure request. Tiling request storage is target plus a fixed tiling-position enum; it is not a rectangle request. Do not infer native client resize from remote-transition presentation operations.

`WindowManager.AdminXPCListener.listener(_:shouldAcceptNewConnection:)` at unslid `0x1d3505058` checks the `com.apple.private.windowmanager` entitlement and returns false for missing/false entitlement before creating its connection wrapper. This is separate from the ordinary app registration service. The later A/B experiment demonstrates accepted external fixed-tile dispatch; arbitrary-size dispatch remains unproved.

WindowManager.app also defines an `AppKitApplicationConnectionManager` BS listener. Its Objective-C `listener:didReceiveConnection:withContext:` thunk is `0x10008ef2c`, enters `0x10008ec60`, and asynchronously creates an `AppKitApplicationConnection` through `0x10008eea0`/`0x1000750e4`. The connection initializer derives the process identity from the audit token (`audit_token_to_pid`), and caches `com.apple.private.windowmanager.stubs` and `.desktopwindowowner` entitlements. This supports the per-authenticated-app callback ownership, but is not a complete authorization audit.

## Bounded conclusion

Current installed WindowManagement protocol has an authoritative, correlated native resize callback, but no discovered ignore-minimum option or direct arbitrary-app configure-forwarding API for an external compositor. A possible system-level change would need both an authorized arbitrary-size dispatch path in the agent and a narrowly scoped change to AppKit's WindowManager receiver constraint policy. Parent's own-process experiment validates the causal effect of selectively bypassing the two `_confirmSize` call sites while preserving the normal frame/cache/layout/update and response pipeline. It does not establish a deployable system patch. A WindowServer-only min-size-clamp rewrite is not supported by these findings.

This does not prove all macOS IPC is incapable of forced configure. It closes the current WindowManagement request schema and the enumerated admin protocol as unmodified direct solutions. No server, shared cache, sealed-system file, or managed-app process was patched.

## Artifacts

- `interfaces.txt`: complete installed WM and _WM classes, ivars, protocols, method ABI.
- `admin-interfaces.txt`: WindowManager admin and BS service interfaces.
- `receivers-disasm.txt`: request decoders, delegate callback, AppKit callback, fullscreen callback.
- `endpoints-disasm.txt`, `endpoints.txt`: endpoint setup and pure getter results.
- `admin-auth.txt`: privileged admin listener entitlement check.
- `agent-listener*.txt`, `queued-listener.txt`, `connection-register.txt`: server app connection construction.
- `construct.m`, `construct.txt`: isolated secure-codec request construction.
- `wm-symbols.txt`, `agent-symbols.txt`: file-target symbol tables.
- `project/Agent.gpr`: partial Ghidra import of an isolated arm64e copy; automatic analysis reached its 60-second bound with known analyzer errors. No conclusion above relies on its incomplete analysis.

## Follow-up: exact fixed-tiling payload and prepared external client

`xpcTileWindow:completion:` consumes `WindowManager.WindowManagerXPCTilingPositionRequest`. This is confirmed by the installed AdminXPCConnection receiver at `0x1d35018d0` dispatching to `0x1d35013e0`, which calls the request's `rawValue` getter at `0x1d351f5d4`. The request crosses that boundary as six meaningful bytes: UInt32 window ID, one target tag (explicit window versus frontmost), and one position tag. The raw value initializer at `0x1d34f3180` copies exactly those fields. There is no rectangle, custom width, normalized bound, or associated layout value in this payload.

The exact 21 position cases are top, left, bottom, right, center, fill, untile, topLeft, topRight, bottomLeft, bottomRight, leftAndRight, rightAndLeft, topAndBottom, bottomAndTop, quarters, rightQuarters, leftThreeUp, rightThreeUp, topThreeUp, bottomThreeUp. Group cases are unsuitable for a test intended to affect only one fixture window.

The tile handler adds a second authorization gate. `0x1d350b4a4` checks `com.apple.private.windowmanager.spacemanagement` before invoking its AdminXPCListener delegate. This is in addition to the connection-wide `com.apple.private.windowmanager` check. `AdminXPCListener.activate` at `0x1d3504ef8` confirms the endpoint string `com.apple.windowmanager.external`.

`admin-tile.m` is an isolated, purpose-built client. It constructs the genuine request using the installed secure decoder and JSON-backed coder keys `WMXPCTILPOS` (for example `{"topLeft":{}}`) and `WMXPCTILTAR` (`{"window":{"_0":123}}`), then secure-archives and decodes it again before use. The installed request encoder emits its own native dictionary representation, so no custom bytes are sent to the server. The helper accepts only the explicitly named fixture ID and one-window positions.

The executable has been ad-hoc signed with both exact observed entitlement names. In `--prepare 123 topLeft`, `SecTaskCopyValueForEntitlement` reports both as true, and request codec validation succeeds (584 bytes). Prepare mode does not create a connection or send a request. No request was sent during preparation; the parent subsequently performed the tightly scoped live test below. Successful self-entitlement reads alone would not prove remote acceptance.

A successful fixed tile is a finite-layout configure proof, not an arbitrary rectangle backend.

## External fixed-tile A/B result (parent-executed, 2026-09-23)

The parent ran the prepared client's `--send <fixtureWindowID> topLeft` against two separately created disposable fixture processes. Both reported successful replies. The parent measured native NSWindow frame, content size, redraw, and an independent WindowServer query; callback success alone was not the acceptance test.

| Fixture | Minimum / initial native frame size | Final native frame size | Final native content size | Independent server size |
| --- | --- | --- | --- | --- |
| Unmodified AppKit policy, window 8352 | 2000x1400 / 720x552 | 2000x1400 | 2000x1368 | 2000x1400 |
| Own-process receiver policy experiment, window 8354 | 2000x1400 / 720x552 | 1280x705 | 1280x673 | 1280x705 |

The policy experiment changes exactly the two `_confirmSize:force:` call instructions at unslid AppKit `0x1872c56e8` and `0x1872c57e0` to NOP in that fixture's private copy-on-write pages. The observed minimum remains 2000x1400. The resized content drew at its new native size, and a sibling window remained 720x552. No global shared cache, system volume, WindowManager service, WindowServer process, or user-managed application was modified. This is an isolated causal experiment; it is not an external production backend or permission to inject into managed apps.

This proves that the installed, entitlement-gated external fixed-tile request reaches the AppKit native configure path, and that the receiver's selective constraint policy is sufficient to permit the measured below-minimum tile. The unmodified agent did not prevent that 1280x705 target from being realized when the receiver policy was changed. It does not prove arbitrary rectangle submission, the generality of the modification across application frameworks, or a viable system-level deployment mechanism. Those remain separate unresolved requirements for the user's full layout backend.

Reproducible client artifacts: `/tmp/omniblack-wm-protocol.ldV9HI/admin-tile.m`, `/tmp/omniblack-wm-protocol.ldV9HI/admin-tile.entitlements.plist`, and the signed `/tmp/omniblack-wm-protocol.ldV9HI/admin-tile` executable. The parent owns the fixture source, A/B runner, and runtime measurement logs.
