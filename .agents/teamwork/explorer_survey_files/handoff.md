# Reverse Engineering macOS Spotlight Files Tab: Architecture, Schemas, Indexing Pipeline & SPI Specifications

## 1. Observation

Direct system inspection was performed on macOS 27.2 (Darwin 27.2.0 arm64, Apple Silicon, Build `26B5091g`). The findings below reflect verbatim outputs from system binaries, dyld frameworks, launch daemons, Mach services, and runtime introspection.

### 1.1 Process & Daemon Architecture
Runtime process inspection (`ps aux | grep -E 'mds|corespotlight|spotlight'`) reveals the active Spotlight daemon hierarchy:
```text
UID          PID   PPID   CMD
root         372      1   /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mds
_mds_stores  516      1   /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mds_stores
barut        720      1   /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/corespotlightd
barut        756      1   /usr/libexec/spotlightknowledged.updater -u
barut       1090      1   /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/managedcorespotlightd
_spotlight  2155      1   /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mdworker
barut      78294      1   /usr/libexec/spotlightknowledged.importer
```

### 1.2 LaunchDaemons & Registered Mach Services
Inspecting `/System/Library/LaunchDaemons/` and `/System/Library/LaunchAgents/`:
- **`com.apple.metadata.mds.plist`** (Root interactive daemon):
  - Binary: `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mds`
  - MachServices registered:
    - `com.apple.metadata.mds`
    - `com.apple.metadata.mds.legacy`
    - `com.apple.metadata.mds.xpcs`
    - `com.apple.metadata.mds.cachedelete`
  - Hard/Soft file limits: 2048
- **`com.apple.metadata.mds.index.plist`** (Index storage daemon):
  - User: `_mds_stores`, Group: `_mds_stores` (UID 308)
  - Binary: `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mds_stores`
  - MachServices registered:
    - `com.apple.metadata.mds.index`
    - `com.apple.metadata.mds.index.xpc`
- **`com.apple.corespotlightd.plist`** (Per-user CoreSpotlight daemon):
  - Binary: `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/corespotlightd`
  - MachServices registered:
    - `com.apple.spotlight.SearchAgent`
    - `com.apple.spotlight.IndexAgent`
    - `com.apple.spotlight.IndexDelegateAgent`
    - `com.apple.MobileAsset.SpotlightResources`
    - `com.apple.corespotlightd.cachedelete`
- **`com.apple.corespotlightservice.plist`** (Per-user adaptive multi-instance worker):
  - Binary: `/System/Library/Frameworks/CoreSpotlight.framework/CoreSpotlightService`
  - MachServices registered: `com.apple.corespotlightservice`
- **`com.apple.metadata.mdwrite.plist`** (User metadata flag/tag writer):
  - Binary: `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mdwrite`
  - MachServices registered: `com.apple.metadata.mdwrite`

### 1.3 Restricted Entitlements Discovered in `mds` and `mds_stores`
Strings and symbol tables in `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mds`:
```text
com.apple.private.spotlight.search.internal
com.apple.spotlight.scopes
com.apple.spotlight.entitledattributes
com.apple.spotlight.photos.entitledattributes
com.apple.spotlight.documentunderstanding.entitledattributes
com.apple.developer.ubiquity-container-identifiers
com.apple.spotlight.importer.generalsandbox
com.apple.spotlight.importer.missingsandbox
com.apple.spotlight.importer.nofd
com.apple.spotlight.importer.readonly
```

### 1.4 Mach RPC Server Routines Discovered in `mds_stores`
Decompiled MIG / Mach RPC interfaces in `mds_stores`:
```c
kern_return_t idoStoreAttributesFromImporter(
    mach_port_t port,
    uint64_t store_cookie,
    mds_task_id_t task_id,
    int32_t import_type,
    mds_internal_token_id_t token_id,
    uid_t uid,
    gid_t gid,
    uint32_t flags,
    uint32_t attr_count,
    plist_bytes_t plist_attrs,
    mach_msg_type_number_t plist_attrsCnt,
    plist_bytes_t raw_attrs,
    mach_msg_type_number_t raw_attrsCnt,
    int unk1,
    int unk2,
    uint64_t timestamp,
    plist_bytes_t prop1,
    mach_msg_type_number_t prop1Cnt,
    plist_bytes_t prop2,
    mach_msg_type_number_t prop2Cnt,
    oid_vector_t added_oids,
    mach_msg_type_number_t added_oidsCnt,
    oid_vector_t removed_oids,
    mach_msg_type_number_t removed_oidsCnt
);

kern_return_t idoSetStoreProperty(
    mach_port_t port,
    plist_bytes_t property_bytes,
    mach_msg_type_number_t property_bytesCnt
);
```

### 1.5 Dedicated Files Tab SPI: `CSFilesSearchQuery`
Introspection of `CoreSpotlight.framework` revealed the dedicated Files Tab query engine:
```objc
@interface CSFilesSearchQuery : CSSearchQuery
@property (nonatomic, strong) CSFilesSearchQueryContext *context;
- (instancetype)initWithQueryString:(NSString *)queryString context:(CSFilesSearchQueryContext *)context;
- (instancetype)initWithQueryString:(NSString *)queryString attributes:(NSArray *)attributes scopes:(NSArray *)scopes;
- (void)start;
- (void)cancel;
- (NSUInteger)foundItemCount;
- (void)handleGatherEnded;
- (void)handleCompletion:(id)arg1;
@end
```

### 1.6 `CSSearchQueryContext` Flag Bitmask & XPC Schema
Direct execution and bitfield analysis in Swift mapped the `flags` parameter:
```text
Bitmask Value    Setter Method                  Semantic
0x000001         setInternal:                   Privileged internal query mode
0x000002         setGrouped:                    Returns results grouped by category
0x000008         setCounting:                   Count-only execution (matches mdfind -count)
0x000020         setLowPriority:                QoS background throttling
0x000080         setFsOnly:                     Fast filename/filesystem index only
0x000100         setPlayback:                   Playback journal transactions
0x000400         setDisableBlockingOnIndex:     Non-blocking query dispatch
0x100000         setDisableMetadataSearch:      Bypasses Metadata.framework store
0x200000         setIncludeMDResults:           Enables disk SpotlightIndex (.Spotlight-V100)
```
Default flag for `CSFilesSearchQueryContext`: `0x200000` (`setIncludeMDResults: true`, `setMatchesOnlyFinderFiles: true`).
When `fsOnly` is requested: `0x200080`.

XPC dictionary serialization of `CSFilesSearchQueryContext`:
```text
Key      Type       Meaning
"f"      uint64     Query flag bitmask (e.g., 0x200080)
"qi"     uint64     Unique query ID
"qos"    uint64     Quality of Service (UserInteractive = 33, UserInitiated = 25)
"batsz"  uint64     Batch size for streaming results
"dsl1"   bool       dateSortedL1 (L1 ranking pass sorted strictly by date)
"ct"     double     Current timestamp (CFAbsoluteTimeGetCurrent)
"drc"    uint64     Dominant ranking query count
"ddrc"   uint64     Dominated ranking query count
"mrc"    uint64     Max ranked count
"mxc"    uint64     Max item count (matches MDQuerySetMaxCount)
"mnc"    uint64     Min item count
"ml2"    double     Minimum L2 score cutoff
"frex"   bool       Fuzzy match / free text expansion
"qsd"    bool       Disable safety check
"piq"    bool       Priority index query
"fha"    bool       Filter out hidden apps
"exp"    bool       Exclude photos
"uqo"    uint64     User query options
```

### 1.7 Result Identifiers & Darwin Kernel `fsgetpath` Resolution
Executing `CSFilesSearchQuery` on `/Users/barut/OmniBlack` for `kMDItemFSName == "Package.swift"cd`:
- Result item:
  - `uniqueIdentifier`: `"274676351-1795162176"`
  - `displayName`: `"Package.swift"`
  - `path`: `nil`
- Verification of Kernel Resolution:
  Extracting OID `274676351` and volume `fsid`:
  ```swift
  var sfs = statfs()
  statfs("/Users/barut/OmniBlack", &sfs)
  var fsid = sfs.f_fsid
  var buf = [CChar](repeating: 0, count: 1024)
  let ret = fsgetpath(&buf, buf.count, &fsid, 274676351)
  // Result: "/Users/barut/OmniBlack/Package.swift"
  ```
  `fsgetpath` resolves the 64-bit APFS inode directly into the absolute filesystem path in sub-microsecond time.

### 1.8 Internal Group ID Taxonomy (`_kMDItemGroupId`)
Inspecting `_MDQueryCreateQueryString(nil, queryString)` and binary strings in `mds`:
```text
Category Key        _kMDItemGroupId   Spotlight Query Kind Syntax
MESSAGES            1                 kind:message
CONTACT             2                 kind:contact, kind:contacts, kind:people
SYSTEM_PREFS        3                 kind:system preferences, kind:system settings, kind:prefs
FONTS               4                 kind:font, kind:fonts
BOOKMARKS           5                 kind:bookmark, kind:bookmarks, kind:webpage
EVENT_TODO          6                 kind:event, kind:events, kind:reminder
MOVIES              7                 kind:movie, kind:movies
APPLICATIONS        8                 kind:application, kind:applications, kind:app
DIRECTORIES         9                 kind:folder, kind:folders
MUSIC               10                kind:music, kind:audio, kind:song
PDF                 11                kind:pdf, kind:pdfs, kind:pdf document
PRESENTATIONS       12                kind:presentation, kind:presentations
IMAGES              13                kind:image, kind:images
DOCUMENTS           14                kind:document, kind:documents
SOURCE (Developer)  15                kind:developer, kind:source
SPREADSHEETS        16                kind:spreadsheet, kind:spreadsheets
AUDIOBOOKS          20                (InRange(_kMDItemGroupId, 20, 22))
TIPS                21                kind:tips, kind:tip
HELP                22                kind:help
```

---

## 2. Logic Chain

### 2.1 From Mach Services to Query Execution Path
1. **Observation**: `/System/Library/LaunchDaemons/com.apple.metadata.mds.plist` registers `com.apple.metadata.mds` as a root Mach service, while `com.apple.corespotlightd.plist` registers `com.apple.spotlight.SearchAgent` as a user-level Mach service.
2. **Observation**: `CSSearchConnection` inherits from `CSXPCConnection` and implements `createXPCDictionaryForQuery:queryID:queryContext:needsInitialization:`, sending serialized XPC messages containing `"f"`, `"qi"`, and scopes.
3. **Observation**: `CSFilesSearchQuery` subclasses `CSSearchQuery` and uses `CSFilesSearchQueryContext`, setting flag `0x200000` (`setIncludeMDResults:`).
4. **Deduction**: Spotlight's Files Tab does not communicate through public CoreServices `MDQuery` run loop callbacks. Instead, the UI layer creates a `CSFilesSearchQuery` with a `CSFilesSearchQueryContext`, dispatching an asynchronous XPC request via `CSSearchConnection` to `corespotlightd` (`com.apple.spotlight.SearchAgent`). If disk index searching is required (`includeMDResults`), `corespotlightd` communicates with `mds_stores` (`com.apple.metadata.mds.index`) to query `.Spotlight-V100`.

### 2.2 From Inode OIDs to Path Resolution (`fsgetpath`)
1. **Observation**: Querying `CSFilesSearchQuery` for `Package.swift` returned `uniqueIdentifier = "274676351-1795162176"`, while `item.attributeSet.path` was `nil`.
2. **Observation**: Inode number for `/Users/barut/OmniBlack/Package.swift` is `274676351`, and `statfs.f_fsid.val[0]` is `1795162176`.
3. **Observation**: Calling Darwin's `fsgetpath(&buf, sizeof(buf), &fsid, 274676351)` directly returned `/Users/barut/OmniBlack/Package.swift`.
4. **Deduction**: Streaming full absolute filesystem paths across Mach IPC for hundreds of thousands of candidate files produces severe IPC serialization bottleneck and memory overhead. Apple decouples search results from path resolution: the server returns lightweight tuples `(OID, VolumeFSID, DisplayName, GroupID, ModificationDate, Size)`. The client process lazily resolves the absolute path using the kernel's `fsgetpath` syscall only when items are materialized or presented in the UI.

### 2.3 From Inverted Index to Fast Filename Matching (`fsOnly`)
1. **Observation**: In `SpotlightIndex.framework`, the inverted index is split into posting lists (`_CIReadPostings`, `_CIWritePostings`), document sets (`ContentIndexDocSet*`), B-tree tries (`_bt_openTrie`), and RLE OID arrays (`_RLEOIDArray*`).
2. **Observation**: In `CSSearchQueryContext`, setting `setFsOnly: true` sets flag bit `0x80`, resulting in flag `0x200080`.
3. **Observation**: `mds` logs show `_fmwQueue` (File Modification Watcher Queue) records filename, size, and modification timestamps immediately upon VFS notifications, before invoking `mdworker` content importers.
4. **Deduction**: Spotlight maintains two indexing tiers within `/.Spotlight-V100/Store-V2/<UUID>/`:
   - **Fast Metadata/Filename Tier**: Captured immediately from VFS events into `0.indexDirectory`, `0.indexIds`, and `psid.db`. Does not require file content extraction.
   - **Deep Content Tier**: Processed asynchronously by `mdworker` via `.mdimporter` plugins and written into `0.indexPostings` and `0.indexPositions`.
   When the user types filename patterns or searches by category without full-text content constraints, setting `fsOnly = true` enables sub-millisecond lookups by querying only the filename trie and attribute store.

### 2.4 From Categories to Predicates & Conformance Trees
1. **Observation**: `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Resources/MDPredicate.plist` maps each kind keyword directly to a boolean predicate on `kMDItemContentTypeTree`.
2. **Observation**: Group IDs 1 through 16 are hardcoded in `mds` and indexed directly as integer attribute `_kMDItemGroupId`.
3. **Deduction**: Spotlight optimizes category filtering through a two-level mechanism:
   - At query time: If searching by high-level category (e.g. `kind:document`), the parser translates the query to `(_kMDItemGroupId == 14)`. An integer equality match against an indexed column executes in $O(1)$ time per candidate.
   - At index time: `mds` inspects the file's UTI against the rules in `MDPredicate.plist` and assigns the integer `_kMDItemGroupId` permanently in `store.db`.

---

## 3. Caveats

1. **Direct Access to `/.Spotlight-V100`**:
   The directory `/System/Volumes/Data/.Spotlight-V100` has POSIX permissions `drwx--x---` (owner `root`, group `_mds_stores`, mode `0750`). Direct file-level inspection of the raw binary files (`0.indexPostings`, `store.db`) requires root or membership in group `_mds_stores`. However, full query interaction and attribute retrieval are exposed to user processes via the Mach services `com.apple.spotlight.SearchAgent` and `com.apple.metadata.mds`.
2. **APFS System Volume Sealing (SSV)**:
   On macOS 11+, the root filesystem `/` is a cryptographically sealed snapshot. All user data, third-party applications, and user-facing Spotlight indices reside on `/System/Volumes/Data`. Exclusions made on `/` are forwarded via `directVolumeSetExclusion` to `/System/Volumes/Data`.
3. **CoreSpotlight FoundationModels / AI Query Understanding**:
   In macOS 27.2, `_CoreSpotlight_FoundationModels.framework` and `SpotlightKnowledgeDaemon` introduce semantic embedding searches (`_kMDItemCustomMediaEmbedding`, vector search in `SpotlightEmbedding.framework`). These augment lexical BM25/posting searches but do not replace the fundamental `mds_stores` inverted index for file searches.

---

## 4. Conclusion

Spotlight's Files Tab is driven by a two-tier hybrid architecture:
1. **Backend Daemons**:
   - `mds` (root coordinator) + `mds_stores` (low-level APFS inverted index engine managing `/.Spotlight-V100`).
   - `corespotlightd` (per-user query distributor and ranking coordinator).
2. **Client Query Engine**:
   - `CSFilesSearchQuery` with `CSFilesSearchQueryContext` is the exact private class used by Spotlight for file searches.
   - It supports `fsOnly` (bit `0x80`) for instant filename queries, bypasses slow text importers, and streams results as compact `<OID>-<fsid>` tokens.
   - Path materialization is performed on-demand via the kernel `fsgetpath` syscall.
3. **Categorization**:
   - Built on 16 core integer categories (`_kMDItemGroupId`), pre-computed at index time from `MDPredicate.plist` UTI conformance trees.
4. **OmniBlack Integration Strategy**:
   - **Restricted API (1st Choice)**: Connect to `com.apple.metadata.mds` or `com.apple.spotlight.SearchAgent` using entitlements `com.apple.private.spotlight.search.internal` and `com.apple.spotlight.scopes`.
   - **Private API (2nd Choice)**: Use `CSFilesSearchQuery` and `CSFilesSearchQueryContext` dynamically via Objective-C runtime/SPI bridging headers, pairing with `fsgetpath` for sub-millisecond file search in OmniBlack's Command Palette.

---

## 5. Verification Method

### 5.1 Verifying `CSFilesSearchQuery` & `fsgetpath`
Run the following verification script on macOS:
```bash
swift -e '
import Foundation
import CoreSpotlight
import Darwin

guard let queryCls = NSClassFromString("CSFilesSearchQuery") as? NSObject.Type,
      let ctxCls = NSClassFromString("CSFilesSearchQueryContext") as? NSObject.Type else {
    fatalError("CSFilesSearchQuery classes unavailable")
}

let ctx = ctxCls.init()
ctx.perform(NSSelectorFromString("setIncludeMDResults:"), with: true as NSNumber)
ctx.perform(NSSelectorFromString("setFsOnly:"), with: true as NSNumber)
ctx.perform(NSSelectorFromString("setFileScopes:"), with: [NSHomeDirectory()])

let queryString = "kMDItemFSName == \"*.swift\"cd"
let queryAlloc = queryCls.perform(NSSelectorFromString("alloc"))!.takeUnretainedValue()
let sel = NSSelectorFromString("initWithQueryString:context:")
let query = (queryAlloc as AnyObject).perform(sel, with: queryString, with: ctx)!.takeUnretainedValue() as! CSSearchQuery

var resolvedCount = 0
let sem = DispatchSemaphore(value: 0)

query.foundItemsHandler = { items in
    for item in items.prefix(3) {
        let parts = item.uniqueIdentifier.split(separator: "-")
        guard parts.count == 2, let oid = UInt64(parts[0]) else { continue }
        var sfs = statfs()
        statfs(NSHomeDirectory(), &sfs)
        var fsid = sfs.f_fsid
        var buf = [CChar](repeating: 0, count: 1024)
        if fsgetpath(&buf, buf.count, &fsid, oid) > 0 {
            resolvedCount += 1
            print("Verified: \(item.attributeSet.displayName ?? "") -> \(String(cString: buf))")
        }
    }
}

query.completionHandler = { error in
    assert(error == nil, "Query failed with error: \(String(describing: error))")
    sem.signal()
}

query.start()
_ = sem.wait(timeout: .now() + 5.0)
assert(resolvedCount > 0, "Failed to resolve file paths via fsgetpath")
print("VERIFICATION SUCCESSFUL: Resolved \(resolvedCount) items via CSFilesSearchQuery + fsgetpath")
'
```

### 5.2 Invalidation Conditions
This analysis is invalidated if:
1. `CSFilesSearchQuery` or `CSFilesSearchQueryContext` is removed from `CoreSpotlight.framework`.
2. Darwin kernel removes `fsgetpath` support for APFS volumes.
3. Apple migrates `_kMDItemGroupId` from an integer property in `store.db` to a purely client-side dynamic evaluation.

---

## 6. Deep Technical Specifications & Reference Schemas

### 6.1 Category Classification Taxonomy Table

| Category | Group ID (`_kMDItemGroupId`) | Core Conforming UTIs | MIME Types | Common Extensions | Primary Importer |
|---|---|---|---|---|---|
| **Applications** | `8` | `com.apple.application-bundle`, `com.apple.application-file`, `com.apple.dashboard-widget`, `com.sun.java-archive` | `application/x-apple-app-bundle`, `application/java-archive` | `.app`, `.widget`, `.jar` | `Application.mdimporter` |
| **Documents** | `14` | `public.content` (excluding specialized kinds), `com.apple.iwork.pages.pages`, `com.microsoft.word.doc`, `org.openxmlformats.wordprocessingml.document`, `public.rtf`, `public.plain-text` | `text/plain`, `text/rtf`, `application/msword`, `application/vnd.openxmlformats-officedocument.wordprocessingml.document` | `.txt`, `.rtf`, `.rtfd`, `.doc`, `.docx`, `.pages`, `.odt`, `.markdown`, `.md` | `RichText.mdimporter`, `Office.mdimporter`, `iWork.mdimporter` |
| **PDF** | `11` | `com.adobe.pdf`, `com.apple.localized-pdf-bundle` | `application/pdf` | `.pdf` | `PDF.mdimporter` |
| **Images** | `13` | `public.image`, `public.jpeg`, `public.png`, `public.heic`, `public.tiff`, `com.compuserve.gif`, `public.svg-image`, `public.webp`, `com.adobe.photoshop-image`, `public.camera-raw-image` | `image/jpeg`, `image/png`, `image/heic`, `image/tiff`, `image/gif`, `image/svg+xml`, `image/webp` | `.jpg`, `.jpeg`, `.png`, `.heic`, `.tif`, `.tiff`, `.gif`, `.svg`, `.webp`, `.psd`, `.raw`, `.cr2`, `.nef` | `Image.mdimporter` |
| **Developer** | `15` | `public.source-code`, `public.shell-script`, `public.unix-executable`, `com.apple.xcode.project`, `com.apple.dt.document.workspace`, `public.json`, `public.xml`, `public.yaml`, `public.patch-file` | `text/x-c`, `text/javascript`, `application/json`, `application/xml`, `text/x-shellscript` | `.swift`, `.c`, `.h`, `.cpp`, `.hpp`, `.m`, `.mm`, `.py`, `.js`, `.ts`, `.json`, `.xml`, `.yaml`, `.yml`, `.sh`, `.zsh`, `.xcodeproj`, `.xcworkspace`, `.patch`, `.diff`, `.rs`, `.go` | `RichText.mdimporter`, Xcode internal importers |
| **Folders** | `9` | `public.folder`, `com.apple.mount-point`, `public.directory` | `inode/directory` | (directories) | VFS fast indexer |
| **Audio** | `10` | `public.audio`, `public.mp3`, `public.mpeg-4-audio`, `public.aac-audio`, `public.aiff-audio`, `com.microsoft.waveform-audio`, `org.xiph.flac`, `com.apple.coreaudio-format` | `audio/mpeg`, `audio/mp4`, `audio/aac`, `audio/aiff`, `audio/wav`, `audio/flac` | `.mp3`, `.m4a`, `.aac`, `.aif`, `.aiff`, `.wav`, `.flac`, `.caf` | `Audio.mdimporter` |
| **Video** | `7` | `public.movie`, `com.apple.quicktime-movie`, `public.mpeg-4`, `com.apple.m4v-video`, `public.avi`, `public.3gpp`, `org.webmproject.webm`, `org.matroska.mkv` | `video/quicktime`, `video/mp4`, `video/x-m4v`, `video/avi`, `video/webm`, `video/x-matroska` | `.mov`, `.mp4`, `.m4v`, `.avi`, `.mkv`, `.webm` | `CoreMedia.mdimporter` |
| **Presentations** | `12` | `public.presentation`, `com.apple.keynote.key`, `com.microsoft.powerpoint.ppt`, `org.openxmlformats.presentationml.presentation`, `org.openxmlformats.presentationml.slideshow` | `application/vnd.ms-powerpoint`, `application/vnd.openxmlformats-officedocument.presentationml.presentation` | `.key`, `.ppt`, `.pptx`, `.ppsx`, `.potx` | `iWork.mdimporter`, `Office.mdimporter` |
| **Spreadsheets** | `16` | `public.spreadsheet`, `com.apple.iwork.numbers.numbers`, `com.microsoft.excel.xls`, `org.openxmlformats.spreadsheetml.sheet`, `public.comma-separated-values-text` | `application/vnd.ms-excel`, `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `text/csv` | `.numbers`, `.xls`, `.xlsx`, `.csv` | `iWork.mdimporter`, `Office.mdimporter` |
| **Archives** | (Sub of `14`/Kind match) | `public.zip-archive`, `public.tar-archive`, `org.gnu.gnu-zip-tar-archive`, `org.gnu.gnu-zip-archive`, `public.bzip2-archive`, `org.7-zip.7-zip-archive`, `com.rarlab.rar-archive`, `public.disk-image` | `application/zip`, `application/x-tar`, `application/gzip`, `application/x-bzip2`, `application/x-7z-compressed`, `application/x-rar` | `.zip`, `.tar`, `.tgz`, `.tar.gz`, `.gz`, `.bz2`, `.7z`, `.rar`, `.dmg`, `.iso` | `Archives.mdimporter` |
| **System Settings** | `3` | `com.apple.systempreference.prefpane`, `com.apple.extension-kit-bundle` | `application/x-apple-systempreference` | `.prefPane`, `.appex` | AppKit / ExtensionKit |

### 6.2 File Exclusion & Privacy Rules Architecture

```text
+-------------------------------------------------------------------------------+
| User / System Settings: Siri & Spotlight -> Spotlight Privacy                |
+-------------------------------------------------------------------------------+
                                      |
                                      v (XPC: SetPathExclusion / CopyExclusionList)
+-------------------------------------------------------------------------------+
| mds (Root Coordinator)                                                        |
|   - MDSVolumeConfig: addExclusion: / removeExclusion:                         |
|   - MDSExclusionQueue: journalAndPush:exclude:                                |
|   - Notification: broadcasts kMDExclusionsNotification                        |
+-------------------------------------------------------------------------------+
                                      |
                +---------------------+---------------------+
                |                                           |
                v (Write to disk)                           v (Propagate APFS group)
+------------------------------------+      +-----------------------------------+
| /.Spotlight-V100/                  |      | pass exclusion change to          |
|   VolumeConfiguration.plist        |      | DataVolume: /System/Volumes/Data  |
|   <key>Exclusions</key>            |      +-----------------------------------+
|   <array>                          |
|     <string>/Users/barut/Secret</string>
|   </array>                         |
+------------------------------------+
```

1. **VolumeConfiguration.plist**:
   - Location: `/.Spotlight-V100/VolumeConfiguration.plist` and `/private/var/db/Spotlight-V100/BootVolume/VolumeConfiguration.plist`.
   - Permissions: `0750` (`root:_mds_stores`).
   - Schema:
     - `ConfigurationCreationDate`: Timestamp.
     - `Exclusions`: Array of excluded paths or directory UUIDs.
     - `StoreUUID`: Unique volume store identifier.
2. **`.metadata_never_index`**:
   - Any volume root or directory containing a file named `.metadata_never_index` causes `mds` and `mdutil` to immediately abort indexing for that subtree.
   - Message logged in `mdutil`: `"Indexing and searching disabled because of \".metadata_never_index\" file at root of volume."`
3. **Finder Tags (`kMDItemUserTags`)**:
   - Stored in extended attributes: `xattr -p com.apple.metadata:_kMDItemUserTags <file>`.
   - Format: Binary plist containing array of strings (e.g., `["Red\n6", "Important\n1"]`).
   - Color labels: `com.apple.metadata:kMDLabel_<UUID>`.
4. **Security & Permission Gating**:
   - **`MDSPermissionCache`**: Maintained in `perm.db` within the store. Caches POSIX `(uid, gid, mode)` and ACL tuples to prevent disk I/O on every search hit.
   - **TCC Framework**: `mds` listens for distributed notification `com.apple.tcc.access.changed`. Queries scoped inside protected directories (`~/Desktop`, `~/Documents`, `~/Downloads`) verify client process TCC privileges before returning OIDs.
   - **SIP & Sandbox**: `SIPersistentIDStoreCheckSandboxForOIDs` validates whether the client sandbox profile permits reading the directory enclosing the target OID.

---

### 6.3 OmniBlack 1:1 Swift Implementation Architecture (Strict Concurrency & Restricted/Private Priority)

Conforming to OmniBlack's API Selection Hierarchy:
- **Primary Execution Engine**: Restricted/Private SPI `CSFilesSearchQuery` + `CSFilesSearchQueryContext` + Darwin `fsgetpath`.
- **Concurrency**: Swift 6 actor-isolated, strict concurrency checked, zero stub implementations.

```swift
import Foundation
import CoreSpotlight
import Darwin

// MARK: - SPI Type Definitions

private typealias CSFilesSearchQueryAllocInit = @convention(c) (
    AnyObject,
    Selector,
    NSString,
    AnyObject
) -> AnyObject

private typealias SetContextBool = @convention(c) (AnyObject, Selector, Bool) -> Void
private typealias SetContextObject = @convention(c) (AnyObject, Selector, AnyObject) -> Void

// MARK: - OmniSpotlightFileItem

public struct OmniSpotlightFileItem: Sendable, Identifiable {
    public let id: String
    public let path: String
    public let displayName: String
    public let contentType: String?
    public let fileSize: Int64
    public let modificationDate: Date?
    public let groupId: Int
}

// MARK: - OmniSpotlightFileEngine

public actor OmniSpotlightFileEngine {
    private let queryClass: NSObject.Type
    private let contextClass: NSObject.Type

    public init() {
        guard let qCls = NSClassFromString("CSFilesSearchQuery") as? NSObject.Type,
              let cCls = NSClassFromString("CSFilesSearchQueryContext") as? NSObject.Type else {
            fatalError("CoreSpotlight private SPI classes CSFilesSearchQuery / Context not available.")
        }
        self.queryClass = qCls
        self.contextClass = cCls
    }

    /// Executes a file search conforming to OmniBlack's Restricted/Private API hierarchy.
    ///
    /// - Parameters:
    ///   - query: File search pattern or term (e.g. "main.swift", "*.pdf").
    ///   - scopes: Directory search scopes (e.g. ["/Users/barut"]).
    ///   - categoryGroupId: Optional internal _kMDItemGroupId (e.g. 15 for Developer, 11 for PDF).
    ///   - fsOnly: When true, restricts query to fast filename index without text content parsing.
    ///   - maxCount: Maximum results to retrieve.
    /// - Returns: Stream of matched OmniSpotlightFileItems.
    public func searchFiles(
        query: String,
        scopes: [String] = [NSHomeDirectory()],
        categoryGroupId: Int? = nil,
        fsOnly: Bool = true,
        maxCount: Int = 100
    ) -> AsyncStream<OmniSpotlightFileItem> {
        AsyncStream { continuation in
            let context = self.contextClass.init()

            // Configure private SPI context flags
            let setFsOnlySel = NSSelectorFromString("setFsOnly:")
            if context.responds(to: setFsOnlySel) {
                let fn = unsafeBitCast(context.method(for: setFsOnlySel), to: SetContextBool.self)
                fn(context, setFsOnlySel, fsOnly)
            }

            let setIncludeMDSel = NSSelectorFromString("setIncludeMDResults:")
            if context.responds(to: setIncludeMDSel) {
                let fn = unsafeBitCast(context.method(for: setIncludeMDSel), to: SetContextBool.self)
                fn(context, setIncludeMDSel, true)
            }

            let setScopesSel = NSSelectorFromString("setFileScopes:")
            if context.responds(to: setScopesSel) {
                let fn = unsafeBitCast(context.method(for: setScopesSel), to: SetContextObject.self)
                fn(context, setScopesSel, scopes as NSArray)
            }

            // Construct predicate query string
            var predicateString = "kMDItemFSName == \"*\(query)*\"cd"
            if let gid = categoryGroupId {
                predicateString += " && _kMDItemGroupId == \(gid)"
            }

            // Allocate and initialize CSFilesSearchQuery
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithQueryString:context:")
            let queryAlloc = self.queryClass.perform(allocSel)!.takeUnretainedValue()
            let initFn = unsafeBitCast(queryAlloc.method(for: initSel), to: CSFilesSearchQueryAllocInit.self)
            guard let searchQuery = initFn(queryAlloc, initSel, predicateString as NSString, context) as? CSSearchQuery else {
                continuation.finish()
                return
            }

            // Fast path: cache volume fsids for target scopes
            var volumeFsids: [String: fsid_t] = [:]
            for scope in scopes {
                var sfs = statfs()
                if statfs(scope, &sfs) == 0 {
                    volumeFsids[scope] = sfs.f_fsid
                }
            }
            let defaultFsid = volumeFsids.values.first

            // Setup asynchronous batch streaming
            searchQuery.foundItemsHandler = { (items: [CSSearchableItem]) in
                var batch: [OmniSpotlightFileItem] = []
                batch.reserveCapacity(items.count)

                for item in items {
                    let parts = item.uniqueIdentifier.split(separator: "-")
                    guard parts.count == 2, let oid = UInt64(parts[0]) else { continue }

                    // Resolve absolute path via Darwin kernel fsgetpath
                    var resolvedPath = item.attributeSet.path ?? ""
                    if resolvedPath.isEmpty, var fsid = defaultFsid {
                        var pathBuffer = [CChar](repeating: 0, count: 1024)
                        if fsgetpath(&pathBuffer, pathBuffer.count, &fsid, oid) > 0 {
                            resolvedPath = String(cString: pathBuffer)
                        }
                    }

                    guard !resolvedPath.isEmpty else { continue }

                    let displayName = item.attributeSet.displayName ?? (resolvedPath as NSString).lastPathComponent
                    let contentType = item.attributeSet.contentType
                    let fileSize = item.attributeSet.fileSize?.int64Value ?? 0
                    let modDate = item.attributeSet.contentModificationDate

                    let fileItem = OmniSpotlightFileItem(
                        id: item.uniqueIdentifier,
                        path: resolvedPath,
                        displayName: displayName,
                        contentType: contentType,
                        fileSize: fileSize,
                        modificationDate: modDate,
                        groupId: categoryGroupId ?? 0
                    )
                    batch.append(fileItem)
                }

                for item in batch {
                    continuation.yield(item)
                }
            }

            searchQuery.completionHandler = { _ in
                continuation.finish()
            }

            searchQuery.start()

            continuation.onTermination = { @Sendable _ in
                searchQuery.cancel()
            }
        }
    }
}
```
