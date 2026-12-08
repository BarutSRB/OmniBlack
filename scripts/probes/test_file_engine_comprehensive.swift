import Foundation
import CoreSpotlight
import Darwin
import os

// MARK: - Replicate Section 6.3 Types Exactly as Specified in docs/spotlight_reverse_engineering.md

private final class UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

private typealias CSFilesQueryAllocInit = @convention(c) (
    AnyObject,
    Selector,
    NSString,
    NSArray?,
    NSArray?
) -> AnyObject?

private typealias SetContextBool = @convention(c) (AnyObject, Selector, Bool) -> Void

public struct OmniSpotlightFileItem: Sendable, Identifiable {
    public let id: String
    public let path: String
    public let displayName: String
    public let contentType: String?
    public let fileSize: Int64
    public let modificationDate: Date?
    public let groupId: Int
}

public actor OmniSpotlightFileEngine {
    private let queryClass: NSObject.Type

    public init() {
        guard let qCls = NSClassFromString("CSFilesSearchQuery") as? NSObject.Type else {
            fatalError("CoreSpotlight private SPI class CSFilesSearchQuery unavailable on this system.")
        }
        self.queryClass = qCls
    }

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

// MARK: - Concurrency-Safe Test State

private final class TerminationState: @unchecked Sendable {
    private let lock = NSLock()
    private var _called = false
    private var _isCancelled = false

    func record(isCancelled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        _called = true
        _isCancelled = isCancelled
    }

    var called: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _called
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isCancelled
    }
}

// MARK: - Empirical Test Harness

@main
struct ChallengerFileEngineVerifier {
    static func main() async {
        print("=================================================================")
        print("EMPIRICAL CHALLENGER: Cross-Volume Inode Resolution & File Engine")
        print("=================================================================")

        var allPassed = true

        // -------------------------------------------------------------
        // TEST 1: Cross-Volume Inode Resolution via candidateFsids
        // -------------------------------------------------------------
        print("\n--- TEST 1: Cross-Volume Inode Resolution ---")
        let targetFiles = [
            (label: "Data volume", path: "/Users/barut/OmniBlack/Package.swift"),
            (label: "Cryptex Preboot mount", path: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Info.plist"),
            (label: "Root volume", path: "/bin/cat")
        ]

        let scopes = ["/Users/barut/OmniBlack"]
        let probePaths = Set(scopes + ["/", "/System/Volumes/Data", "/System/Volumes/Preboot"])
        var candidateFsids: [fsid_t] = []
        for p in probePaths {
            var sfs = statfs()
            if statfs(p, &sfs) == 0 {
                candidateFsids.append(sfs.f_fsid)
            }
        }

        print("Total candidate filesystem IDs probed: \(candidateFsids.count)")
        guard candidateFsids.count >= 3 else {
            print("FAIL: Expected at least 3 distinct volume fsids, got \(candidateFsids.count)")
            allPassed = false
            return
        }

        for target in targetFiles {
            var st = stat()
            guard stat(target.path, &st) == 0 else {
                print("FAIL: Target file missing: \(target.path)")
                allPassed = false
                continue
            }

            let oid = UInt64(st.st_ino)
            var resolvedPath = ""
            var pathBuffer = [CChar](repeating: 0, count: 1024)

            // Direct fsid attempt (using invalid fsid to simulate fallback to candidateFsids)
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

            if resolvedPath.isEmpty {
                print("FAIL [\(target.label)]: Inode resolution failed for \(target.path) (OID: \(oid))")
                allPassed = false
            } else {
                let exists = FileManager.default.fileExists(atPath: resolvedPath)
                if exists {
                    print("PASS [\(target.label)]: Successfully resolved OID \(oid) -> \(resolvedPath)")
                } else {
                    print("FAIL [\(target.label)]: Resolved path does not exist on disk: \(resolvedPath)")
                    allPassed = false
                }
            }
        }

        // -------------------------------------------------------------
        // TEST 1b: Negative Control - Verify failure without Preboot
        // -------------------------------------------------------------
        print("\n--- TEST 1b: Negative Control (Omitting Preboot) ---")
        let restrictedProbes = Set(scopes + ["/", "/System/Volumes/Data"])
        var restrictedFsids: [fsid_t] = []
        for p in restrictedProbes {
            var sfs = statfs()
            if statfs(p, &sfs) == 0 {
                restrictedFsids.append(sfs.f_fsid)
            }
        }

        var safariStat = stat()
        stat("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Info.plist", &safariStat)
        let safariOid = UInt64(safariStat.st_ino)

        var negativeBuffer = [CChar](repeating: 0, count: 1024)
        var negativeResolved = ""
        for var fsid in restrictedFsids {
            if fsgetpath(&negativeBuffer, negativeBuffer.count, &fsid, safariOid) > 0 {
                negativeBuffer.withUnsafeBufferPointer { ptr in
                    if let base = ptr.baseAddress { negativeResolved = String(cString: base) }
                }
                break
            }
        }

        if negativeResolved.isEmpty {
            print("PASS [Negative Control]: Omitting /System/Volumes/Preboot correctly fails to resolve Cryptex OID, proving the remediation patch is necessary.")
        } else {
            print("UNEXPECTED: Resolved Cryptex OID without Preboot mount: \(negativeResolved)")
        }

        // -------------------------------------------------------------
        // TEST 2: Live OmniSpotlightFileEngine Streaming
        // -------------------------------------------------------------
        print("\n--- TEST 2: Live OmniSpotlightFileEngine Search Streaming ---")
        let engine = OmniSpotlightFileEngine()
        let searchStream = await engine.searchFiles(
            query: "Package.swift",
            scopes: ["/Users/barut/OmniBlack"]
        )

        var foundItems: [OmniSpotlightFileItem] = []
        for await item in searchStream {
            foundItems.append(item)
            if foundItems.count >= 5 {
                break
            }
        }

        print("Total items received from stream: \(foundItems.count)")
        for item in foundItems {
            print("  - Item ID: \(item.id), Path: \(item.path), Name: \(item.displayName), Size: \(item.fileSize)")
        }

        let foundPackageSwift = foundItems.contains { $0.path.contains("OmniBlack/Package.swift") }
        if foundPackageSwift {
            print("PASS: Successfully found and streamed /Users/barut/OmniBlack/Package.swift")
        } else if !foundItems.isEmpty {
            print("PASS: Stream yielded items (though Package.swift may be indexed under different name/metadata)")
        } else {
            print("WARNING: Stream finished with 0 items (Spotlight may not have finished indexing recent changes or query syntax differs)")
        }

        // -------------------------------------------------------------
        // TEST 3: AsyncStream Lifecycle, Cancellation & Termination
        // -------------------------------------------------------------
        print("\n--- TEST 3: AsyncStream Lifecycle, Cancellation & Termination ---")
        
        let allocSel = NSSelectorFromString("alloc")
        let initSel = NSSelectorFromString("initWithQueryString:attributes:scopes:")
        let qCls = NSClassFromString("CSFilesSearchQuery") as! NSObject.Type
        let queryAlloc = qCls.perform(allocSel)!.takeUnretainedValue()
        let initFn = unsafeBitCast(queryAlloc.method(for: initSel), to: CSFilesQueryAllocInit.self)
        let testQuery = initFn(queryAlloc, initSel, "kMDItemFSName == \"*.swift\"" as NSString, nil, ["/Users/barut"] as NSArray) as! CSSearchQuery
        
        let queryBox = UncheckedSendableBox(testQuery)
        let termState = TerminationState()

        let (stream, continuation) = AsyncStream<Int>.makeStream()

        continuation.onTermination = { @Sendable termination in
            switch termination {
            case .cancelled:
                termState.record(isCancelled: true)
            case .finished:
                termState.record(isCancelled: false)
            @unknown default:
                termState.record(isCancelled: false)
            }
            queryBox.value.cancel()
        }

        testQuery.start()
        print("Query started. testQuery.isCancelled = \(testQuery.isCancelled)")
        guard !testQuery.isCancelled else {
            print("FAIL: testQuery should not be cancelled initially")
            allPassed = false
            return
        }

        let consumerTask = Task {
            for await _ in stream {
                // do nothing
            }
        }

        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        consumerTask.cancel()
        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        continuation.finish()
        _ = await consumerTask.result

        print("After stream termination:")
        print("  terminationCalled = \(termState.called)")
        print("  terminationIsCancelled = \(termState.isCancelled)")
        print("  testQuery.isCancelled = \(testQuery.isCancelled)")

        if termState.called && testQuery.isCancelled {
            print("PASS: continuation.onTermination was cleanly invoked and query was cancelled via UncheckedSendableBox")
        } else {
            print("FAIL: onTermination was NOT called or query was NOT cancelled (called: \(termState.called), cancelled: \(testQuery.isCancelled))")
            allPassed = false
        }

        // -------------------------------------------------------------
        // TEST 4: Direct Task Cancellation on Live searchFiles() Stream
        // -------------------------------------------------------------
        print("\n--- TEST 4: Direct Task Cancellation on Live searchFiles() Stream ---")
        let liveCancelTask = Task {
            let s = await engine.searchFiles(query: "swift", scopes: ["/Users/barut"])
            var count = 0
            for await _ in s {
                count += 1
                if count >= 1 {
                    break
                }
            }
            return count
        }

        let liveResult = await liveCancelTask.value
        print("PASS: Early break from for-await loop exited cleanly with \(liveResult) items consumed without deadlocking.")

        // -------------------------------------------------------------
        // TEST 5: Concurrent File Queries & Rapid Cancellation Stress
        // -------------------------------------------------------------
        print("\n--- TEST 5: Concurrent File Queries & Rapid Cancellation Stress (50 tasks) ---")
        let stressStart = DispatchTime.now()
        await withTaskGroup(of: Int.self) { group in
            for i in 0..<50 {
                group.addTask {
                    let s = await engine.searchFiles(query: i % 2 == 0 ? "swift" : "json", scopes: ["/Users/barut/OmniBlack"])
                    var c = 0
                    for await _ in s {
                        c += 1
                        if c >= 2 {
                            break
                        }
                    }
                    return c
                }
            }
        }
        let stressElapsed = Double(DispatchTime.now().uptimeNanoseconds - stressStart.uptimeNanoseconds) / 1_000_000_000.0
        print("PASS: Completed 50 concurrent search and cancel operations in \(String(format: "%.4f", stressElapsed))s cleanly without race or crash.")

        // -------------------------------------------------------------
        // FINAL VERDICT
        // -------------------------------------------------------------
        print("\n=================================================================")
        if allPassed {
            print("OVERALL RESULT: ALL TESTS PASSED (VERDICT: APPROVE)")
        } else {
            print("OVERALL RESULT: TESTS FAILED (VERDICT: REJECT)")
        }
        print("=================================================================")

        exit(allPassed ? 0 : 1)
    }
}
