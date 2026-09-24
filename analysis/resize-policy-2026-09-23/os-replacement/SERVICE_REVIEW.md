# Independent endpoint and replacement-service review

2026-09-23. Read-only review; no service launch or modification by reviewer.

## Verdict

No remaining blocker for the controlled single-window experiment after three confirmed reply-ABI fixes. This is a laboratory protocol receiver and native resize sender, not a functional replacement for all macOS WindowManager responsibilities.

Reviewed service source SHA256: e080a0000d3865101523969ae0f515ed889b249c225ec8b5ad611be1bd681ade, `/tmp/omniblack-wm-replacement.iaTFtK/replacement.m`.

## Confirmed and corrected defects

Original implementation declared these reply blocks as a single NSError argument. Real framework call-site block descriptors prove they each take two arguments:

- `proposeKeyWindowWithInfo:reply:`: `(NSString *result, NSError *error)`, descriptor referenced at WindowManagement unslid 0x18ed99098.
- `proposeMainWindowWithInfo:reply:`: `(NSString *result, NSError *error)`, descriptor referenced at 0x18ed9940c.
- `performSynchronousBridgedWindowManagementOperation:replyHandler:`: `(SLSBridgedWindowManagementOperationResult *result, NSError *error)`, descriptor at 0x18ed9964c.

The final reviewed source correctly passes `nil, error` for these deliberately unsupported operations. The old one-argument calls could have serialized the NSError as the result and left the error argument undefined. The successful initial resize fixture did not hit these unsupported operations, so its resize evidence remains valid; unrelated operations required correction before testing a real app.

`retrieveStagesWithReply:` is correctly `(NSDictionary *, NSError *)`; the transaction completion block correctly takes one NSError. Evidence is the file-only LLDB output `service-reply-blocks.txt`, plus `service-replies.txt` and `/tmp/omniblack-wm-protocol.ldV9HI/wm-symbols.txt` block descriptors.

## Target and ordering checks

Connection PID comes from the real audit token. A resize command must match that PID, an activated connection, and a CGWindowID previously paired with its private windowIdentifier by a native transaction snapshot. Duplicate active matches are rejected. The native request carries that identifier; it does not broadcast a guessed CGWindowID. Callback handling and command dispatch use the same main queue. No direct concurrent mutation of the map was found on this path.

The fixture results carry the exact request UUID in the sent request and response, await a native resize event and a content draw at 100x68, then check native100x100/min640x480 plus independent server100x100 and unchanged sibling. A transport transaction acknowledgement alone does not establish draw completion. The result appropriately uses the native and server observations as well.

The service only records window snapshots, does not implement full action/fence handling, and answers unrelated features as unsupported or empty. Window destruction/reconnection lifecycle handling and general untrusted-command validation are incomplete. They are outside this fresh-connection, trusted-command single-resize proof and prevent treating this file as a production backend. No expanded scope is required for the bounded fixture.

## Endpoint cache patch

Reviewed `/tmp/omniblack-os-replacement/redirect-cache.py` SHA256 ef61af2d97c108e4aad75e7cf4e8454ea8a7d637dc4bd9b04208f2fd522fd087 (initial serverxx endpoint variant).

Exact `.03` subcache UUID, WindowManagement UUID, old complete NUL-terminated endpoint, equal replacement length and code-page signatures are validated. Assertions cannot be disabled: script explicitly rejects optimized Python. The target must be a symlink resolving to the original source, and the script writes a separate file then atomically replaces that symlink. Original OS files are not written.

Independent byte comparison with configure-cache-endpoint-manifest.json: source/output SHA256 values match, equal file sizes, exactly61 changed bytes. Twenty-nine changed bytes lie inside the intended30-byte C string (one byte coincidentally unchanged); the other32 are the changed code-page hash at0x7ccce42–0x7ccce61. No other bytes differ. This review does not cover a later endpoint-string edit until its exact assertions/hash evidence is refreshed.

## Sandbox evidence

Installed Commander One PRO is sandboxed and has no explicit global Mach lookup exception. Installed `/System/Library/Sandbox/Profiles/application.sb` permits the normal `com.apple.windowmanager.server` name at711, and an unconditional `(global-name-regex "_OpenStep$")` within top-level `allow mach-lookup` from570 through716. There are no explicit deny mach-lookup or mach-send forms in that file. The proposed isolated `org.omniblack.wmprobe_OpenStep` endpoint matches that existing allowance without editing Commander entitlements or system policy. A successful actual BSServiceConnection remains required; profile allowance alone does not establish transport acceptance.
