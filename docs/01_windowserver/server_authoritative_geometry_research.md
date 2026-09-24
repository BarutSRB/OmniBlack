# Server-authoritative native geometry research

2026-09-22. Installed macOS 27.2, build 26B5091g, Apple Silicon.

OmniBlack must remain outside managed applications. No per-app injection, resident agent, method swizzling, or application-memory patch is an acceptable backend. This constraint supersedes the earlier exploratory client-agent direction. The isolated injected test processes were closed, their staged libraries were removed, and Dock was restored. No system component has been patched.

## Result

Universal ownership successfully authorizes foreign WindowServer geometry changes. It does not make native client geometry server-authoritative. Two independent client-side caches in macOS retain the application's dimensions. Copying those functions into OmniBlack would not change the functions executing inside macOS clients.

The evidence supports investigating a system-wide geometry policy change in the macOS SkyLight/AppKit stack. This would be an OS modification consumed by clients, while OmniBlack itself remains external. A WindowServer-only patch has not been shown to override both caches. Native below-minimum resize using only the external compositor remains **unverified**.

## Reproduced behavior

2026-09-23 follow-up: [native receiver-policy experiment](../../analysis/resize-policy-2026-09-23/README.md) reproduced failure even above the declared minimum and demonstrated native 300×200 resize/redraw by bypassing two WindowManagement receiver validation calls in a disposable process. A separate entitled client also drove Apple's existing fixed-tile callback: the modified fixture accepted approximately 1280×705 despite its retained 2000×1400 minimum, while the unchanged control clamped to that minimum. This supports a selective OS client-framework policy change, not a completed arbitrary-rectangle backend for unmodified applications. Both fourteen-step controls passed; installed frameworks were not changed.

The fixture had two ordinary AppKit windows. Both declared a 640×480 minimum. Their content views recorded their actual layout dimensions and draw counts.

1. The ordinary AX size handler requesting 300×200 produced a 640×480 native frame and 640×448 content.
2. With Dock unloaded and recovery armed, OmniBlack's real bridge claimed universal ownership with return code zero.
3. Foreign shape submission accepted 300×200. A smaller immediate result from the submitting connection did not establish durable native client geometry.
4. Atomic shape plus movement reached the client's normal move handler. The client reapplied 640×480, retained 640×448 content, and did not redraw at 300 pixels wide.
5. A separate process-local private-setter experiment demonstrated that the client can redraw below its minimum. This is evidence about the ownership boundary, **not an accepted OmniBlack implementation or an external-compositor success**.

No full OmniBlack daemon was installed or launched during these tests. The ownership fixture linked the current OmniBridge implementation. User application windows were not used for the ownership experiment.

## Confirmed owners and barriers

| Component | Established behavior | Implication |
| --- | --- | --- |
| WindowServer universal owner | Authorizes foreign mutations through its rights checks | Necessary for compositor control; does not alter client layout policy |
| `CGXWindow::shape_window` | Changes native server shape/backing geometry and advances shared generation | A valid server mutation is still insufficient for client reflow |
| Locked bounds | Modifies the transform stack | Presentation geometry, not a native resize acknowledgment |
| Package constraints | Updates native tiled-space solver metadata | Does not overwrite `NSWindow` minimum size |
| Owner movement event | Subtype 4 carries full server geometry | AppKit subsequently reads cached geometry rather than blindly adopting that payload |
| SkyLight client shape cache | Skips shared-generation refresh for locally owned connections | The owning app can read stale dimensions even before AppKit's own cache is considered |
| `NSCGSWindow.frame` | Replaces returned dimensions with cached `_size` when `_cachedFlags` bit 0 is set | Fixing only lower SkyLight geometry does not force AppKit to accept the new size |
| WindowManager resize request | Calls `_confirmSize:force:` with `force = false` | Its screen-constraint option does not bypass minimum sizes |

The rights-grant completion notification, type 813, is real. It refreshes the lower SkyLight owner/rights cache from the server and can change which connection is treated as owner. Transferring ownership also changes rights/event semantics and does not, by itself, clear AppKit's size cache. It must not be described as a discovered native resize protocol.

## Build-specific investigation sites

These are **unvalidated counterfactual instruction changes**, not an installable patch. Addresses are unslid; no ASLR-dependent addresses belong in production code.

| Image UUID | Unslid address | Current instruction | Investigative change |
| --- | --- | --- | --- |
| AppKit `96B08568-0412-377C-8DA9-42921276CC5D` | `0x1875354f8` | `68 00 00 36`: conditional skip of cached dimensions | `03 00 00 14`: unconditional skip, retaining the separate queued-size path |
| SkyLight `4960CB24-A64F-3724-93EA-7D4C340F305D` | `0x18299895c` | `80 01 00 37`: owned-connection skip | Removing this branch exposes owned windows to generation comparison |
| Same SkyLight image | `0x18299979c` | `20 01 00 37`: owned-connection invalidation skip | Removing this branch allows the lower invalidation helper to proceed |

The AppKit site also matches the installed dyld subcache `dyld_shared_cache_arm64e.01` at file offset `0x71354f8`; that subcache UUID is `50ADF859-893C-3873-8856-DCC96E771685`. This mapping verifies the source of the inspected bytes, not bootability of a modified cache.

Blindly applying the three changes is not justified. A client can update its local cached geometry before WindowServer has processed its transaction. Invalidating that cache too early can replace a newer pending size with an older server size. Preserving AppKit's queued-property bit alone does not prove ordering through server completion.

## Required ordering contract

The external native resize must have an explicit authority and completion order:

1. Preserve newer client geometry while its transaction is pending.
2. After that transaction completes, observe the current server generation and authoritative frame.
3. Refresh the lower SkyLight shape cache and prevent AppKit from replacing the settled server dimensions with stale cached dimensions.
4. Deliver the normal geometry event and verify client frame, content layout, redraw, and independent server bounds.

`SLSTransactionGetDecodeTimestamp`, at unslid `0x18274c400`, reads a timestamp under the transaction lock without waiting. It is **not a successful acknowledgment**: `_SLSTransactionWaitSource` also stores a nonzero synthetic timestamp after its 500 ms receive timeout, and its callback path discards a success argument. A nonzero result cannot justify replacing pending geometry. Normal server acknowledgment follows transaction decoding, which is also distinct from presentation completion.

The direct shape setter holds the backing-store lock across its Mach send, but the shape getter uses a different window-cache mutex. The setter releases that cache mutex before sending. Those locks do not establish a common ordering gate. AppKit's corresponding mutex covers local property clearing and asynchronous transaction submission, not successful server completion.

A selective server-authoritative mode is a different contract from globally disabling caches. In that mode OmniBlack's committed frame would govern managed windows, application size changes would become requests, and successful configure acknowledgment would identify which native client geometry is current. Ordinary unmanaged windows should keep their existing contract. No existing end-to-end implementation of that mode has been verified. The three byte substitutions above do not implement it. No sleeps or arbitrary retry delays establish the missing ordering contract.

## Reproducible read-only check

From the repository root:

```sh
swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -O \
  scripts/probes/geometry_authority_audit.swift -o /tmp/omniblack-geometry-audit
/tmp/omniblack-geometry-audit
```

The Swift probe loads the installed frameworks into its own process, checks image UUIDs, executable ranges, original instructions, and surrounding control flow. It emits JSON and fails closed on an unsupported build. It does not attach to applications or write executable memory or system files. `matching` means the inspected build matches the evidence; `applied` and `nativeResizeVerified` remain false.

The optimized Swift 6 strict-concurrency build passed with warnings treated as errors, and all three installed instruction sites and their checked context matched. This is a cold research tool; it changes no compositor hot path, allocations, bridging, or runtime state.

## Current system-modification boundary

This host reports SIP disabled, **Authenticated Root enabled**, and a sealed read-only root snapshot. Its dyld caches reside under the OS Cryptex path. Administrative access is not available noninteractively. Changing the authenticated OS/shared cache therefore requires a separate boot/integrity and privileged deployment procedure; disabling SIP alone does not establish that procedure. See Apple's [signed system volume description](https://support.apple.com/en-ca/guide/security/secd698747c9/web).

No installer, boot-policy change, framework replacement, or live WindowServer patch was attempted. Before installation is justified, the completion contract and a recoverable test boot must be established. Existing fingerprint matches are not proof that a patched cache is safe to boot or that native resize works.

## Evidence and acceptance boundary

Ghidra and matching disassembly identified the shape handler, move event, AppKit frame accessor, normal resize clamp, and cache/transaction paths. Full session artifacts are retained in the task's research directories; this document records the decision-critical installed addresses and observations.

Acceptance requires external-only control with an unmodified test application: below-minimum native frame and content redraw, unchanged declared minimum, exact targeting among two windows, repeated resize/move, preservation of a pending client resize, and recovery when the application exits. A submission result, a smaller texture, or a debugger-assisted private setter is insufficient.
