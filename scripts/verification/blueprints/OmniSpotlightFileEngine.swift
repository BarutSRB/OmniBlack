import Foundation
import CoreSpotlight
import Darwin

// MARK: - Sendable Concurrency Box for CoreSpotlight Private Classes

private final class UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

// MARK: - SPI Calling Conventions

private typealias CSFilesQueryAllocInit = @convention(c) (
    AnyObject,
    Selector,
    NSString,
    NSArray?,
    NSArray?
) -> AnyObject?

private typealias SetContextBool = @convention(c) (AnyObject, Selector, Bool) -> Void

// MARK: - File Result Model

public struct OmniSpotlightFileItem: Sendable, Identifiable {
    public let id: String
    public let path: String
    public let displayName: String
    public let contentType: String?
    public let fileSize: Int64
    public let modificationDate: Date?
    public let groupId: Int
}

// MARK: - OmniSpotlightFileEngine (Actor-Isolated)

public actor OmniSpotlightFileEngine {
    private let queryClass: NSObject.Type

    public init() {
        guard let qCls = NSClassFromString("CSFilesSearchQuery") as? NSObject.Type else {
            fatalError("CoreSpotlight private SPI class CSFilesSearchQuery unavailable on this system.")
        }
        self.queryClass = qCls
    }

    /// Asynchronously streams file search results using Spotlight's private CSFilesSearchQuery engine.
    ///
    /// - Parameters:
    ///   - query: Filename search term or pattern (e.g. "Config", "*.swift").
    ///   - scopes: Filesystem directory scopes (default: user home directory).
    ///   - categoryGroupId: Optional _kMDItemGroupId (e.g. 15 for Developer, 11 for PDF).
    ///   - fsOnly: When true, sets flag 0x200080 for fast filename B-tree index lookup.
    ///   - maxCount: Maximum number of items to return.
    /// - Returns: An AsyncStream yielding materialized OmniSpotlightFileItems.
    public func searchFiles(
        query: String,
        scopes: [String] = [NSHomeDirectory()],
        categoryGroupId: Int? = nil,
        fsOnly: Bool = true,
        maxCount: Int = 100
    ) -> AsyncStream<OmniSpotlightFileItem> {
        AsyncStream { continuation in
            var predicateString = "kMDItemFSName == \"*\(query)*\"cd"
            if let gid = categoryGroupId {
                predicateString += " && _kMDItemGroupId == \(gid)"
            }

            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithQueryString:attributes:scopes:")
            let queryAlloc = self.queryClass.perform(allocSel)!.takeUnretainedValue()
            let initFn = unsafeBitCast(queryAlloc.method(for: initSel), to: CSFilesQueryAllocInit.self)
            
            let requestedAttributes = ["kMDItemFSName", "kMDItemContentType", "kMDItemFSSize", "kMDItemFSContentChangeDate"] as NSArray
            guard let searchQuery = initFn(queryAlloc, initSel, predicateString as NSString, requestedAttributes, scopes as NSArray) as? CSSearchQuery else {
                continuation.finish()
                return
            }

            // Optional fast-path context tuning
            if (searchQuery as AnyObject).responds(to: NSSelectorFromString("queryContext")),
               let ctx = (searchQuery as AnyObject).perform(NSSelectorFromString("queryContext"))?.takeUnretainedValue() as? NSObject {
                let setFsOnlySel = NSSelectorFromString("setFsOnly:")
                if ctx.responds(to: setFsOnlySel) {
                    let fn = unsafeBitCast(ctx.method(for: setFsOnlySel), to: SetContextBool.self)
                    fn(ctx, setFsOnlySel, fsOnly)
                }
            }

            // Pre-calculate candidate volume filesystem IDs (fsid) for scopes and system roots
            var candidateFsids: [fsid_t] = []
            let probePaths = Set(scopes + ["/", "/System/Volumes/Data", "/System/Volumes/Preboot"])
            for probePath in probePaths {
                var sfs = statfs()
                if statfs(probePath, &sfs) == 0 {
                    candidateFsids.append(sfs.f_fsid)
                }
            }

            let queryBox = UncheckedSendableBox(searchQuery)

            searchQuery.foundItemsHandler = { (items: [CSSearchableItem]) in
                var batch: [OmniSpotlightFileItem] = []
                batch.reserveCapacity(items.count)

                for item in items {
                    let parts = item.uniqueIdentifier.split(separator: "-")
                    guard parts.count == 2, let oid = UInt64(parts[0]) else { continue }
                    let storeOrFsid = String(parts[1])

                    var resolvedPath = item.attributeSet.path ?? ""
                    if resolvedPath.isEmpty {
                        var pathBuffer = [CChar](repeating: 0, count: 1024)

                        // 1. Direct fsid attempt using parts[1]
                        if let fsidVal = Int32(storeOrFsid) {
                            var directFsid = fsid_t(val: (fsidVal, 0))
                            if fsgetpath(&pathBuffer, pathBuffer.count, &directFsid, oid) > 0 {
                                pathBuffer.withUnsafeBufferPointer { ptr in
                                    if let base = ptr.baseAddress {
                                        resolvedPath = String(cString: base)
                                    }
                                }
                            }
                        }

                        // 2. Candidate volume scopes resolution
                        if resolvedPath.isEmpty {
                            for var fsid in candidateFsids {
                                if fsgetpath(&pathBuffer, pathBuffer.count, &fsid, oid) > 0 {
                                    pathBuffer.withUnsafeBufferPointer { ptr in
                                        if let base = ptr.baseAddress {
                                            resolvedPath = String(cString: base)
                                        }
                                    }
                                    break
                                }
                            }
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
                queryBox.value.cancel()
            }
        }
    }
}
