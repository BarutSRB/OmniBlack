# Native below-minimum resize: receiver-policy experiment

2026-09-23, macOS 27.2 (26B5091g), Apple Silicon. SIP disabled; AMFI boot argument enabled. Authenticated Root remains enabled. OmniWM was already stopped and stayed stopped.

## Result and limit

Real-application follow-up: [Commander One PRO at 100×100](commander-one/README.md) did **not** succeed through the current unmodified external routes: both native and server size remained 950×550. Its original frame was restored. The fixture bypass below was not applied to Commander One, whose explicit anti-attach behavior blocked the diagnostic debugger attachment.

A precisely located AppKit policy change allows the existing WindowManagement receiver to perform a real below-minimum native resize. In a disposable process, bypassing two `_confirmSize:force:` calls made frame and size requests produce a 300×200 native window, 300×168 content, a fresh content draw, and independently queried 300×200 WindowServer bounds. The declared minimum remained 640×480. A second window remained unchanged. Ordinary AX size requests still clamped to 640×480.

This is a **causal experiment in a modified disposable process**, not an external backend resizing an unmodified app. The probe writes only copy-on-write pages in its own process. It is not an injection mechanism or a proposed per-application backend. No installed framework, shared cache, WindowServer, Apple agent, or user application was patched. Normal exit restores the original instructions before terminating.

The result identifies a better system-modification candidate than disabling geometry caches globally: change the authenticated native configure policy while retaining normal setters, layout, redraw, and transactions. Selective management policy, external arbitrary-size dispatch, and deployment as an OS framework change remain unimplemented.

A further **external fixed-tiling A/B test succeeded**: a separate, entitled process sent `xpcTileWindow:completion:` through Apple's existing agent. The unchanged control expanded to its 2000×1400 minimum; the modified fixture accepted approximately 1280×705 and redrew content at 1280×673 while retaining that minimum. Independent WindowServer bounds agreed. A subsequent bottom-right request moved the same native-sized window; its sibling stayed unchanged. This establishes the external native callback chain for a fixed tile with a modified receiver. It does not establish arbitrary rectangles or deployment for unmodified applications. [Recorded observations](external-admin-results.json) retain the distinction and whole-point rounding.

## Controlled observations

| Operation | Native frame | Native content | Result |
| --- | --- | --- | --- |
| Installed AX handler, request 300×200 | 640×480 | 640×448 | Clamped |
| Installed `setFrame:display:` control | 300×200 | 300×168 | Native draw and independent server size verified |
| Universal-owner shape plus move, request 680×500 | 720×552 | 720×520 | Client unchanged despite request exceeding minimum |
| Universal-owner shape plus move, request 300×200 | 720×552 | 720×520 | Client unchanged |
| Installed WM frame / frame without screen constraint / size receiver | 640×480 | 640×448 | All clamped |
| Same WM receiver, two validation calls bypassed | 300×200 | 300×168 | All three forms redrew natively; server query agreed |

All controls retained the 640×480 declared minimum. The above-minimum foreign resize is significant: the failure is not explained solely by the minimum. It reproduces the client-geometry ownership barrier in [the earlier investigation](../../docs/01_windowserver/server_authoritative_geometry_research.md).

`external-shape-results.json` records the exact-target universal-owner experiment using current OmniBridge and a separate observer. Both shape/move requests received actual move notifications before client readback; the sibling was unchanged. No smaller durable server shape was observed in this run. Shape submission returning zero is not evidence of client reflow. Dock was temporarily unloaded with an independent process-exit recovery watcher, then restored. The reusable policy runner below does not stop Dock or claim universal ownership.

An initial discarded harness read cached bounds before pending native transactions settled and exhausted its move-event deadline. The corrected run uses fresh `SLSWindowQuery` results and actual move events. Client-originated controls observe server convergence, not elapsed time. A timeout never counts as success.

## Exact policy sites

AppKit UUID: `96B08568-0412-377C-8DA9-42921276CC5D`.

Method: `-[NSWindow _resizeFromWindowManagerWithTargetGeometry:springSettings:completion:]`.

| Geometry | Unslid address | Method offset | Original bytes | Experimental bytes |
| --- | --- | --- | --- | --- |
| Frame | `0x1872c56e8` | `0x90` | `3e fd 35 94` | `1f 20 03 d5` |
| Size | `0x1872c57e0` | `0x188` | `00 fd 35 94` | `1f 20 03 d5` |

Both original instructions call the `_confirmSize:force:` stub with `force = false`. Validation mutates the requested size through a pointer; its return value is unused. Bypassing it preserves the requested size for the normal native setter. The separate screen-constraint logic and all cached-geometry getters remain unchanged.

The probe checks UUID, method image-relative offset, original instruction words, and same-page boundary before writing. It uses `mach_task_self()`, copy-on-write protection, instruction-cache invalidation, and restored read/execute protection. Unknown builds fail closed. Independent review found no blocker for this bounded causal experiment.

Skipping the whole validation routine is only a diagnostic test. A system implementation must define which constraints it overrides and which managed windows it controls; the two unconditional NOPs do not implement that policy. Testing covers finite positive sizes and sequential controls, not arbitrary toolkits, complex app layouts, concurrent cross-process ordering, or a success-only remote completion contract.

## Native configure protocol

WindowManagement UUID: `54FA4C44-30E9-3200-B870-5C7D2B75B167`.

`_WMClientResizeWindowRequest` contains request ID, window identifier, target geometry, optional spring settings, and `requiresResponse`. `_WMResizeTargetGeometry` has frame/size, gravity, and `disableScreenConstraining`; its decoder accepts geometry types 1 and 2, with no ignore-minimum field. `NSWMWindowCoordinator` resolves the identifier and performs the native resize on the app main thread. `_WMClientResizeWindowResponseActionInfo` and `WMWindowTransactionAction` carry correlated response/fences.

Completion is not redraw evidence: the controls observe `WM_COMPLETION` before `DRAW`. Assertions use actual content draws, native geometry, and a separate server query.

The app connects to `com.apple.windowmanager.server`, BS domain `com.apple.windowmanager`, service `com.apple.windowmanager.app-service`. It exports the callback receiver; Apple WindowManager owns the callback proxy. This is not a per-app resize service an arbitrary process can call. The request identifier is `_WMWindow.windowIdentifier`, not a CGWindowID encoded as text.

The separate admin interface requires `com.apple.private.windowmanager`; tiling additionally requires `com.apple.private.windowmanager.spacemanagement`. `xpcTileWindow:completion:` carries a target and finite tiling position, not a custom rectangle. No arbitrary native-frame forwarding entry was found in the bounded investigation. Generic bridged geometry operations target spaces/tile spacers; `SLSWMBridgedWindow.setFrame:forceAsync:` updates a newly constructed local model, not another app's NSWindow. Opaque space dictionaries and indirect layout paths were not exhaustively traced.

The external A/B test verified both entitlement gates on this host through actual successful dispatch, native resize/draw, and independent bounds. The endpoint is `com.apple.windowmanager.external`. Its real secure-coded request is `WindowManager.WindowManagerXPCTilingPositionRequest`; JSON-backed coder keys encode an explicit CGWindowID target and one of 21 finite positions. The separate [admin client](admin-tile.m) restricts selectable positions to single-window operations and defaults to prepare-only unless `--send` is specified. It requires an explicit fixture ID and does not broadcast guessed AX tokens.

Fresh runtime enumeration, secure request-codec round-trip, file-target LLDB disassembly, and bounded Ghidra analysis support these findings. [Protocol findings](protocol-findings.md) and [agent callback disassembly](tile-send-disassembly.txt) retain the essential evidence; raw session artifacts remain at `/tmp/omniblack-wm-protocol.ldV9HI`. Incomplete Ghidra analyzer output was not used as evidence of absence.

## Linux comparison

At niri `818678e81e5d6332e9416c21fdf36c24175f3b87`, `src/window/mod.rs:333` takes the maximum of configured and application minima; `src/layout/scrolling.rs:4589` clamps column widths to client limits. There is no minimum bypass to port.

At Hyprland `24e23ca4bb6041014c3b784fdf5012b2fdae89ac`, tiled placement normally ignores size limits, `Window.cpp:1762` sends xdg configure requests, and `XDGShell.cpp:532` sets mapped clients to maximized state. Rendering also handles client-buffer mismatch through crop/scale (`ElementRenderer.cpp:115`, `SurfacePassElement.cpp:30`).

The [xdg-shell protocol](https://raw.githubusercontent.com/wayland-mirror/wayland-protocols/main/stable/xdg-shell/xdg-shell.xml) allows requests below declared minima and requires maximized clients to obey configured geometry. This is a client protocol contract, not native layout manufactured from surface transforms.

Apple documents that [`minSize`](https://developer.apple.com/documentation/AppKit/NSWindow/minSize) excludes the ordinary `setFrame:display:` and animated frame setters from enforcement. The native control verifies that exception on this build.

## Reproduce

```sh
python3 analysis/resize-policy-2026-09-23/run.py --output /tmp/omniblack-policy-baseline
python3 analysis/resize-policy-2026-09-23/run.py --policy-experiment --output /tmp/omniblack-policy-experiment
```

The first command uses unchanged AppKit; the second explicitly opts into the disposable process's policy experiment. Both compile their fixture and independent read-only server probe in a temporary directory with warnings treated as errors. Each runs fourteen controls, checking fresh draws, unchanged declared minima and sibling geometry, and independent server dimensions. The runner accepts no user window IDs.

The optional external test uses `fixture.m --large-minimum` and a second run with `--policy-experiment --large-minimum`; the first window declares 2000×1400. Build `admin-tile.m` with ARC, blocks, Foundation, and Security, then ad-hoc sign it using `admin-tile.entitlements.plist`. `admin-tile --prepare <fixture-window-id> topLeft` validates payload/entitlements without sending; `--send` performs that exact window operation. Observe real client draw and independent server bounds; its success reply precedes animation settlement and is not acceptance evidence by itself. Close each fixture with `quit`. These commands do not change Dock or WindowManager services.

Recorded [baseline](baseline/results.json) and [experiment](experiment/results.json) both passed fourteen steps and exited zero. The [experiment transcript](experiment/transcript.txt) confirms instruction restoration. The [installed-cache audit](installed-cache-audit.json) still matches the unchanged earlier framework fingerprints.

These are cold research tools. No production animation path, bridging, allocation behavior, or duplicated state changed. No product-wide build/test result or perceived responsiveness improvement is claimed.

## Remaining boundary

An external compositor needs authorized arbitrary-size dispatch and a selectively changed OS receiver policy. The native setter mechanism and existing external fixed-tile callback are established with the isolated modified process; the complete external solution for unmodified apps is not.

Authenticated Root remains enabled and noninteractive administrative access is unavailable. A recoverable system-framework deployment has not been prepared or performed. SIP being disabled alone does not make the installed OS Cryptex/shared cache writable or provide that deployment. No installer, reboot, or persistent integrity change is part of this experiment.
