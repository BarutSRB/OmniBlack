# SkyLight: installed macOS versus local archives

Compared on September 13, 2026. This is a local API inventory comparison; no product changes or live private API calls were made.

## Result

The installed SkyLight has **2,914 arm64e exports**. Compared with your latest verified archive, **only two exports were added and none removed**:

- `SLSIsDisplayModeGenlock`
- `SLSGetDisplayModeGenlockClockMultiplier`

Both concern display-mode genlock state. Current machine code confirms that they read a display-mode record: one returns a boolean-shaped value, the other converts a stored float to a double. The observed path obtains display system state, copies a display-mode vector, reads the selected record, and destroys the copy. This establishes display-query behavior, without validating a callable C/Swift declaration or showing an OmniWM performance benefit.

Your older, unversioned `.tbd` has a much larger gap, but its exact macOS version is unknown. Most of that gap already existed in the August runtime snapshots.

## Exact baselines

Archive root: `/Users/barut/OmniWM/macos26api`.

| Baseline | Normalized exports | Added in current | Removed in current |
|---|---:|---:|---:|
| `snapshots/macos-27.0-26A5388g-2026-08-11` | 2,893 | 21 | 0 |
| `snapshots/macos-27.0-26A5406e-2026-08-11` | 2,912 | 2 | 0 |
| `System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight.tbd` | 2,579 | 346 | 11 |
| Installed macOS 27.0 build `26A428` | 2,914 | — | — |

Current framework: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`, read directly from the installed shared cache. UUID: `8A3B348E-4637-3685-92D0-6CBC2F36A234`; source version: `953.5.5`; bundle version: `1.600.0`; dylib current/compatibility versions: `600.0` / `64.0`; minimum OS and SDK: `27.0`.

Both saved runtime snapshots are macOS 27, despite the parent directory being named `macos26api`. Their SkyLight UUIDs are `138483E1-04AD-3366-B2F4-34725EB58ABE` and `1DC6C76E-DA47-35D8-BD2D-F40711AF128C`, respectively. Their export, image-metadata, and snapshot-metadata archives were independently checked against retained SHA256SUMS.

The [archive README](../../README.md) explicitly describes the root `System` directory as an unversioned, partial SDK-style collection. Its stub has 2,305 ordinary symbols plus 137 Objective-C classes; expanding each class into class and metaclass linker names yields 2,579. All target groups include arm64e-macOS. A missing stub name proves a difference from that file, not the macOS release that introduced the API. The SDK bundled with both snapshots is older than those runtimes, so the runtime export archives were used for the versioned comparison.

## What was added between the verified snapshots

Relative to `26A5388g`, current has the two genlock exports plus:

- `SLSPackagesCancelWindowDrag`: already present in `26A5406e`. Its installed implementation resolves a connection port and constructs a small message. No call was made; permissions, target scope, and compatibility with OmniWM's drag lifecycle are unverified.
- **18 Swift ABI exports** for `SLSMenuBarAgentManager.MenuBarMetrics.Global`, its `inExpose` property, and the containing `global` property. These include accessors, metadata, initialization, equality, and Codable conformance records. They are 18 linker symbols around a small data-model addition, not 18 separate features. All 18 already existed in `26A5406e`.

See the [full 21-symbol delta, demangled](macos-27.0-26A5388g-2026-08-11-added-demangled.txt) and [latest two-symbol delta](macos-27.0-26A5406e-2026-08-11-added.txt).

## Additional capabilities absent from the unversioned stub

The 346 added linker names comprise **307 Swift records, 35 ordinary C symbols, and four Objective-C class/metaclass symbols**. The 35 ordinary symbols comprise 29 function names and six constants.

The names most relevant to window-manager investigation are:

| Family | Names absent from the stub | Evidence limit |
|---|---|---|
| Window/display geometry | `SLSTransactionSetWindowCornerRadii`, `SLSTransactionClearWindowCornerRadii`, `SLSCopySpecifiedWindowPath`, `SLSDisplayGetCornerRadii` | All already exported in `26A5388g`; ownership rules and usable signatures were not established here. |
| Display reconfiguration | `SLSTransactionSynchronousDisplayReconfigRegister`, `…ClientReady`, `…Unregister` | Already in `26A5388g`; names alone do not establish suitability for frame animation. |
| Display synchronization | `SLSDisplayCopyDisplaySyncSessionUUID`, `SLSDisplaySyncSessionClient`, associated notifications; the two genlock readers | Session APIs already in `26A5388g`; genlock readers are the only additions after `26A5406e`. |
| Touch and gestures | Direct-touch event/resize shapes, touch-drag regions, `SLSWindowRegisterForSystemGestures`, event local-to-desktop transforms | Already in `26A5388g`; do not infer trackpad/tiling capabilities from names alone. |
| Native fullscreen representation | Objective-C class `SLSWindowManagerFullscreenTileSpace` | Already in `26A5388g`; class presence does not provide a validated fullscreen-control API. |

The 307 Swift additions are concentrated in `SLSMenuBarAgentManager` (266), with privacy-indicator models/generators (37) and `SLSRemoteGestureRecognizerContainer` (4). The two new Objective-C class names relative to the stub are `SLSDisplaySyncSessionClient` and `SLSWindowManagerFullscreenTileSpace`.

All **11 removed stub names are Swift privacy-indicator ABI records**. They include old camera/microphone enum-case signatures, Hashable-related records, a display initializer, and `allowMediaDotsOverControlCenter` accessors. There are no removed ordinary C or Objective-C class names in this comparison. These are symbol-level observations, not a claim that the underlying privacy features disappeared.

### Complete ordinary-symbol additions versus the stub

“First observed” means the earliest supplied artifact containing the exact name, not the API's introduction date. The conventional leading Mach-O underscore is omitted below.

| Symbol | First observed in supplied runtime evidence |
|---|---|
| `SLEventGetLocalToDesktopTransform` | 26A5388g |
| `SLEventHasLocalToDesktopTransform` | 26A5388g |
| `SLEventSetLocalToDesktopTransform` | 26A5388g |
| `SLSCopySpecifiedWindowPath` | 26A5388g |
| `SLSCursorIsVisible` | 26A5388g |
| `SLSDisplayCopyCADisplayUniqueID` | 26A5388g |
| `SLSDisplayCopyDisplaySyncSessionUUID` | 26A5388g |
| `SLSDisplayGetCornerRadii` | 26A5388g |
| `SLSDisplayIsHydraDestination` | 26A5388g |
| `SLSDisplayIsHydraSource` | 26A5388g |
| `SLSGetDisplayModeGenlockClockMultiplier` | 26A428 (current) |
| `SLSGetDisplayPartRect` | 26A5388g |
| `SLSGetServerPID` | 26A5388g |
| `SLSGetTouchDragRegionLegacy` | 26A5388g |
| `SLSIsDisplayModeGenlock` | 26A428 (current) |
| `SLSIsDisplayModeOnlyVisibleInListView` | 26A5388g |
| `SLSPackagesCancelWindowDrag` | 26A5406e |
| `SLSSetHeadroomLimit` | 26A5388g |
| `SLSSidecarGestureEventsSupported` | 26A5388g |
| `SLSTransactionClearWindowCornerRadii` | 26A5388g |
| `SLSTransactionSetWindowCornerRadii` | 26A5388g |
| `SLSTransactionSetWindowDirectTouchEventShape` | 26A5388g |
| `SLSTransactionSetWindowDirectTouchEventShapePath` | 26A5388g |
| `SLSTransactionSetWindowDirectTouchResizeEventShape` | 26A5388g |
| `SLSTransactionSetWindowTouchDragRegion` | 26A5388g |
| `SLSTransactionSynchronousDisplayReconfigClientReady` | 26A5388g |
| `SLSTransactionSynchronousDisplayReconfigRegister` | 26A5388g |
| `SLSTransactionSynchronousDisplayReconfigUnregister` | 26A5388g |
| `SLSWindowRegisterForSystemGestures` | 26A5388g |
| `kSLSAssessmentModeIncludeMenuBarKey` | 26A5388g |
| `kSLSCoordinatedGlassAppearanceSettingsChangeNotificationName` | 26A5388g |
| `kSLSDisplaySyncSessionNotificationInitialized` | 26A5388g |
| `kSLSDisplaySyncSessionNotificationStarted` | 26A5388g |
| `kSLSDisplaySyncSessionNotificationStopped` | 26A5388g |
| `kSLSDisplaySyncSessionUUID` | 26A5388g |

Full lists: [346 added names](unversioned-tbd-added.txt), [11 removed names](unversioned-tbd-removed.txt), [Swift additions demangled](unversioned-tbd-added-swift-demangled.txt), [Swift removals demangled](unversioned-tbd-removed-swift-demangled.txt).

## Internal implementation names

The latest snapshot has 20,242 distinct function-start labels versus 20,257 currently; the raw name difference is 311 added / 296 removed. These are **not API counts**. Labels include offsets from nearby symbols, compiler-generated suffixes, lambda numbering, and implementation helpers.

After accounting for obvious naming noise, the notable internal changes involve structural-region event matching: point-based matching, an event-plus-location matching helper, and an unobscured-event-location helper. A context-region weak-map helper also appears. These are internal function-name observations, not proof of a behavior change, bug fix, callable API, or reduced latency. No old executable code was retained in the archive for a code-to-code behavioral comparison.

No newly exported window movement, focus, transaction-commit, or corner-query API appeared after `26A5406e`.

## Relevance to the current OmniWM source

None of the 21 exports added relative to `26A5388g` is referenced in current `Sources`, `Tests`, or `Package.swift`.

All 44 loader-requested symbols that are SkyLight's own exports are present in the unversioned stub, both snapshots, and the current framework. The 45th loader request, `CGSNewRegionWithRect`, is a CoreGraphics export, confirmed separately in the installed CoreGraphics image; it is not counted as a direct SkyLight export. SkyLight links CoreGraphics.

Existing owner boundaries remain:

- Moves/order: `SkyLight.swift`, `SkyLightTransactionFunctions.swift`, and `AXManager+FrameVisibility.swift`.
- Deferred border geometry: `SkyLight+Corners.swift` and `BorderSurfaceApplier.swift`.
- Native spaces: `SkyLight+Spaces.swift` and `SpaceTracker`.
- Display-mode reads: `Core/Monitor/Monitor.swift`.

`SLSTransactionCommitUsingMethod` and `SLSWindowIteratorGetResolvedCornerRadii` exist in **every** compared artifact, including the root stub. They should not be described as newly discovered OS additions. The existing accepted focus, transaction, observed-size, and deferred-border behavior was not changed.

This comparison establishes no required product fix or new-API adoption. The strongest actual delta since your latest archive is two display-mode queries. The corner/path and touch APIs are older investigation candidates whose signatures and behavior remain to be established if needed for a specific feature.

## Method and verification

- Ran `/usr/bin/dyld_info -exports`, `-function_starts`, and provenance options against only the installed SkyLight image; retained the output here.
- Extracted only matching SkyLight image rows from each compressed `api/native-exports.tsv.zst` and `api/native-function-starts.tsv.zst` archive.
- Compared exact arm64e export names, disregarding address changes. The archived image has no reexport records. Normalized the TBD's explicit Objective-C class entries into class/metaclass names.
- Independently rechecked export counts, differences, TBD normalization, and source-symbol intersections.
- Inspected only the three added C entry points in current machine code; saved the [selected disassembly](added-c-functions-disassembly.txt). No private API was invoked and no ABI was guessed for calling.
- Compiler observed: Apple Swift 6.4; repository remains on Swift 6 with C interoperability. No Swift optimization claim or product build was necessary for symbol comparison.
- The running OmniWM process was observed at the checkout's `.build/out/Products/Debug/OmniWM`. It was not launched, attached, signaled, installed, or replaced. Existing dirty source/test files were preserved.
- No application builds or tests were run because no product code changed. No visual-performance claim is made.

Machine-readable counts: [summary.json](summary.json). Current provenance: [current-provenance.txt](current-provenance.txt). Evidence-file hashes: [SHA256SUMS](SHA256SUMS).
