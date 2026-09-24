# External WindowManager replacement protocol — 2026-09-23

## Verified result

A standalone replacement service received a genuine AppKit client connection, learned the client's CGWindowID-to-WindowManagement identifier mapping from the native transaction stream, and sent an arbitrary 100x100 resize through the installed `_WMClientResizeWindowRequest` callback. The fixture loaded a separately prepared OS shared-cache image at process startup: its AppKit receiver constraint policy and WindowManagement service endpoint were changed offline. There was no injected library, application source modification, live process memory patch, Apple service stop, or global system-file change in this experiment.

The latest test uses the corrected service reply ABIs and a Mach service name matching the installed application's sandbox lookup allowlist. It is still a scoped protocol prototype: unrelated WindowManager actions, ordering, and fences are not implemented. It demonstrates external arbitrary geometry delivery and native reflow/redraw in the controlled fixture, not universal production window management.

## Exact OS registration

`/System/Library/LaunchAgents/com.apple.WindowManager.plist` defines job `com.apple.WindowManager.agent` in the Aqua GUI session, program `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`, and these MachServices:

- `com.apple.windowmanager.server`
- `com.apple.windowmanager.external`
- `com.apple.windowmanager.dragserver`

`launchctl print gui/501/com.apple.WindowManager.agent` showed the original Apple process PID1069 and active managed endpoints. No operation in this slice unloaded or restarted that job.

`WindowManager.app/Contents/Info.plist` declares:

```
BSServiceDomains:
  com.apple.windowmanager:
    MachName: com.apple.windowmanager.server
    Services:
      com.apple.windowmanager.app-service: {}
      com.apple.frontboard.system-service: {}
      com.apple.frontboard.workspace-service:
        DefaultWorkspace: com.apple.WindowManager
```

Thus the native app service is a BoardServices service within a launchd-backed Mach endpoint. Replacing the entire production job would also affect its FrontBoard and drag/admin responsibilities; the test instead publishes a separate explicitly named endpoint.

## Minimal genuine handshake

The installed WindowManager executable creates its `BSServiceConnectionListener` through `listenerWithConfigurator:` at `0x10008db24`. The configurator at `0x10008da3c` obtains `WMXPCInterface.bsServiceDomain` and `.bsAppServiceIdentifier`, then sets domain, service, and delegate. The incoming listener thunk is `0x10008ef2c`; the main-queue construction helper is `0x10008eea0`; connection construction at `0x1000750e4` uses the connection's remote audit token to derive the app PID and caches privileged app roles.

The independently implemented service uses the same framework's listener, real `WMXPCInterface.serviceInterface`, `setInterfaceTarget:`, a serial main target queue, lifecycle handlers, and `activate`. Once active, `[connection remoteTarget]` exposes the genuine `WMXPCClientInterface` proxy. No hand-written XPC wire encoding or per-app RPC shim is needed.

The first separate-process transport test registered `org.omniblack.research.wmtransport.server` using a scratch LaunchAgent and matching scratch app `BSServiceDomains`. Without additional entitlements, it accepted another scratch process and transferred an actual secure-coded `_WMClientResizeWindowRequest` with frame `(70,90,100,100)`. That test alone used an instrumented receiver and did not establish native AppKit reflow. The later fixture tests do.

`listener:didReceiveConnection:withContext:`'s third argument is a coder/context, not the peer audit-token object. The audit token must be obtained from the connection itself. The initial prototype's mistaken context logging was corrected; its failed log is retained as `transport-result.txt` and the successful second attempt as `transport-result-2.txt`.

## Identity, request, and response

Native `WMXPCWindowTransaction.actions` include `WMXPCWindowTransactionAction.properties`. `WMWindowPropertySnapshot` carries both `cgWindowID` and `windowIdentifier`. The prototype retains this mapping within the owning accepted connection and requires a command to match both the audit-token PID and registered CGWindowID. Commands without a live mapping or with ambiguous mappings are rejected. Control commands and callback updates run on the same serial main queue.

The request is constructed as:

```
_WMResizeTargetGeometry.targetGeometryWithFrame:
    contentsGravity:8
    disableScreenConstraining:YES
_WMClientResizeWindowRequest.initWithRequestID:
    windowID:<registered native identifier>
    targetGeometry:<requested rectangle>
    springSettings:nil
    requiresResponse:YES
```

A fresh UUID correlates the outgoing request with the incoming `clientResizeWindowResponseActionInfo.requestID`. The callback geometry uses WindowManagement/WindowServer coordinates; AppKit's bottom-up native frame origin differs while its size agrees.

The prototype's `observed_transaction_ack` log is literal: it observes native transaction payloads and acknowledges them, but does not execute a complete WindowManager action/fence engine. `retrieveStagesWithReply:` returns an empty stage map for this controlled experiment. Unsupported key/main proposals and synchronous bridged operations return explicit errors; they are not simulated successes. This is not suitable as a production replacement service.

Independent review found and corrected three reply ABI errors before the final fixture test:

- `proposeKeyWindowWithInfo:reply:` and `proposeMainWindowWithInfo:reply:` require `(NSString *result, NSError *error)`.
- `performSynchronousBridgedWindowManagementOperation:replyHandler:` requires `(SLSBridgedWindowManagementOperationResult *result, NSError *error)`.
- `retrieveStagesWithReply:` is `(NSDictionary *, NSError *)`; transaction completion is `(NSError *)`.

Descriptor evidence: `/tmp/omniblack-cache-deploy.OFABjl/service-reply-blocks.txt`. The independent reviewer found no additional material target/guard defect for the controlled single-resize scope. This is not approval of unimplemented production behavior.

## Startup OS endpoint redirection

The installed `+[WMXPCInterface machServiceName]` getter is at unslid `0x18eda7c24`. Its constant NSString is at unslid `0x1e2e40080`; its 30-byte UTF-8 text begins at unslid `0x18edaea7d`:

```
com.apple.windowmanager.server
```

`string-address.m` obtains those addresses from the unmodified framework in its own process. Equal-length replacements retain the existing constant length and terminating NUL.

The parent prepared two alternate shared caches:

- `/tmp/omniblack-os-replacement/configure-cache`: endpoint `org.omniblack.wmprobe.serverxx` (30 bytes).
- `/tmp/omniblack-os-replacement/sandbox-configure-cache`: endpoint `org.omniblack.wmprobe_OpenStep` (30 bytes).

Both also contain the parent's offline AppKit policy changes at unslid `0x1872c56e8` and `0x1872c57e0`, leaving the native setter/cache/layout path intact. Cache preparation, file offsets, signature-page rehashing, and startup-loader evidence belong to the parent artifacts. The fixture uses `DYLD_SHARED_REGION=private` and `DYLD_SHARED_CACHE_DIR=<cache>` before launch; this service does not modify the fixture or its memory.

The system application sandbox explicitly allows `com.apple.windowmanager.server` at `/System/Library/Sandbox/Profiles/application.sb:711`, and permits global names matching `_OpenStep$` at line716. The second custom endpoint uses that existing name rule; no sandbox profile or application entitlement was changed. Commander One PRO's installed entitlement list includes app-sandbox true and no temporary Mach lookup exception. Whether that unmodified third-party app actually loads the alternate cache and connects is a separate parent-owned runtime experiment; the unsandboxed fixture result does not prove it.

## Native arbitrary-size fixture evidence

Final repeated run: `run-openstep-native.py /tmp/omniblack-os-replacement/sandbox-configure-cache`.

- Genuine fixture PID21453 advertised target window8412 and sibling8413.
- Target began at720x552, minimum640x480, content720x520.
- Explicit FIFO command selected PID21453/window8412 and rectangle100,180,100,100.
- Native `RESIZE_EVENT8412`, then `DRAW8412 100 68` occurred.
- Final NSWindow frame size100x100, content100x68; minimum remained640x480.
- Sibling remained at its original position,720x552, minimum640x480.
- Native response UUID9595C74A-C742-4495-BADB-57E76DD405C1 matched the outgoing request.
- Independent server probe initially saw the old720x552 geometry, then confirmed100x100 on the next query. Callback completion alone was not treated as server convergence.
- Fixture exited normally; custom LaunchAgent bootout returned0.

Evidence: `openstep/native-result.json`, `openstep/native-transcript.txt`, `openstep/replacement.log`, and `openstep/replacement-error.log` (empty). The earlier first-endpoint run is in `native-result.json` and `native-transcript.txt` at this directory's root.

## Bounded namespace alternative

The standalone `subset-probe.c` allocated a valid requestor receive right and send right, then invoked `bootstrap_subset` with the current bootstrap port. The installed API returned125 with output port0. It never created a subset, so it never attempted to register or replace Apple's service name. This closes that particular legacy API on this host, not every possible launchd namespace mechanism. Both bootstrap_subset and bootstrap_create_service are deprecated in the installed SDK; deprecation warnings were retained.

## Reuse and cleanup

Source: `replacement.m`.

Latest scratch app: `openstep/OpenStepReplacement.app`.

Latest scratch LaunchAgent: `openstep/replacement.launchd.plist`, label `org.omniblack.wmprobeopenstep`.

Private FIFO: `openstep/control.fifo` (0600, owner checked, no symlink allowed).

Accepted explicit command format, one JSON object per line:

```
{"pid":21453,"wid":8412,"frame":[100,180,100,100]}
```

The example IDs belong to an exited fixture and must not be reused. The service requires freshly observed registration. The parent owns any later service launch and third-party application experiment. No service from this slice is intended to remain installed after testing.
