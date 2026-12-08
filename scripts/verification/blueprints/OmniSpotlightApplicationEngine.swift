import Foundation
import CoreServices
import Darwin

// MARK: - Private Objective-C SPI Protocols

@objc private protocol _LSLocalizedStringRecordSPI {
    func stringValue() -> String?
    func stringValueWithPreferredLocalizations(_ localizations: [String]) -> String?
    func defaultStringValue() -> String?
    func allStringValues() -> [String: String]?
}

@objc private protocol _LSClaimRecordSPI {
    var claimIdentifier: String? { get }
    var URLSchemes: [String]? { get }
}

@objc private protocol _LSApplicationRecordSPI {
    var bundleIdentifier: String? { get }
    var localizedName: String? { get }
    var localizedShortName: String? { get }
    var URL: Foundation.URL? { get }
    var executableURL: Foundation.URL? { get }
    var shortVersionString: String? { get }
    var bundleVersion: String? { get }
    var claimRecords: NSSet? { get }
    var infoDictionary: AnyObject? { get }
    var isLaunchProhibited: Bool { get }
    var _localizedName: AnyObject? { get }
}

@objc private protocol _LSApplicationWorkspaceObserverProtocol: NSObjectProtocol {
    @objc optional func applicationsDidInstall(_ apps: [AnyObject])
    @objc optional func applicationsDidUninstall(_ apps: [AnyObject])
    @objc optional func applicationsDidUpdateMetadata(_ apps: [AnyObject])
}

// MARK: - Data Entities

public struct OmniSpotlightAppItem: Sendable, Identifiable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let displayName: String
    public let localizedNames: [String]
    public let alternateNames: [String]
    public let urlSchemes: [String]
    public let bundleURL: URL
    public let executableURL: URL
    public let shortVersion: String
    public let isRootVolume: Bool
    public let isAppProtectionHidden: Bool
}

public struct BiomeLaunchStats: Sendable {
    public let countDay: Int
    public let countWeek: Int
    public let countMonth: Int
    public let countYear: Int
    public let mostRecentTimestamp: Double
    public let launchTimestamps: [Date]

    public var frecencyScore: Double {
        Double(countDay) * 1.0 + Double(countWeek) * 0.5 + Double(countMonth) * 0.2 + Double(countYear) * 0.05
    }
}

// MARK: - Biome SEGB Stream Reader (User-Space Frecency)

public final class BiomeAppLaunchTracker: Sendable {
    private let streamPath: String

    public init() {
        self.streamPath = NSString(string: "~/Library/Biome/streams/restricted/App.InFocus/local").expandingTildeInPath
    }

    public func loadLaunchStats() -> [String: BiomeLaunchStats] {
        guard let enumerator = FileManager.default.enumerator(atPath: streamPath) else { return [:] }
        var segmentPaths: [String] = []
        while let file = enumerator.nextObject() as? String {
            // Tombstone & lock filtering: exclude subdirectories and tombstone files
            if !file.contains("tombstone") && !file.hasSuffix("lock") {
                segmentPaths.append((streamPath as NSString).appendingPathComponent(file))
            }
        }
        segmentPaths.sort()

        let now = Date().timeIntervalSinceReferenceDate
        var appEvents: [String: [Double]] = [:]

        // Process the most recent 512KB segments
        for path in segmentPaths.suffix(4) {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { continue }
            data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let length = rawBuffer.count
                guard length >= 32, base[0] == 0x53, base[1] == 0x45, base[2] == 0x47, base[3] == 0x42 else { return }

                var offset = 32
                while offset < length - 68 {
                    // Check for Protobuf Tag 0x32 (Bundle ID string)
                    if base[offset] == 0x32 {
                        let strLen = Int(base[offset + 1])
                        if strLen > 3 && strLen < 80 && offset + 2 + strLen <= length {
                            let strData = Data(bytes: base + offset + 2, count: strLen)
                            if let bid = String(data: strData, encoding: .utf8), bid.contains(".") {
                                // Scan backwards for Tag 0x21 (Timestamp fixed64)
                                var ts: Double = 0.0
                                for scan in max(0, offset - 30)..<offset {
                                    if base[scan] == 0x21 && scan + 9 <= length {
                                        ts = UnsafeRawPointer(base + scan + 1).loadUnaligned(as: Double.self)
                                        break
                                    }
                                }
                                if ts > 700_000_000 && ts <= now {
                                    appEvents[bid, default: []].append(ts)
                                }
                            }
                        }
                    }
                    offset += 1
                }
            }
        }

        var result: [String: BiomeLaunchStats] = [:]
        for (bid, timestamps) in appEvents {
            var cDay = 0, cWeek = 0, cMonth = 0, cYear = 0
            var maxTs: Double = 0.0
            var dates: [Date] = []
            dates.reserveCapacity(timestamps.count)

            for ts in timestamps {
                if ts > maxTs { maxTs = ts }
                let dt = now - ts
                if dt <= 86_400 { cDay += 1 }
                if dt <= 604_800 { cWeek += 1 }
                if dt <= 2_592_000 { cMonth += 1 }
                if dt <= 31_536_000 { cYear += 1 }
                dates.append(Date(timeIntervalSinceReferenceDate: ts))
            }
            result[bid] = BiomeLaunchStats(
                countDay: cDay,
                countWeek: cWeek,
                countMonth: cMonth,
                countYear: cYear,
                mostRecentTimestamp: maxTs,
                launchTimestamps: dates
            )
        }
        return result
    }
}

// MARK: - OmniSpotlightApplicationEngine (Actor-Isolated)

public actor OmniSpotlightApplicationEngine {
    private var appsByBundleID: [String: OmniSpotlightAppItem] = [:]
    private var launchStats: [String: BiomeLaunchStats] = [:]
    private let biomeTracker = BiomeAppLaunchTracker()
    private var vnodeSources: [DispatchSourceFileSystemObject] = []
    private var workspaceObserver: AnyObject?
    private var rescanTask: Task<Void, Never>?

    public init() {}

    /// Asynchronous factory ensuring complete initialization under Swift 6 strict concurrency.
    public static func create() async -> OmniSpotlightApplicationEngine {
        let engine = OmniSpotlightApplicationEngine()
        await engine.bootstrap()
        return engine
    }

    /// Asynchronous bootstrap method for actor initialization.
    public func bootstrap() {
        reloadApplications()
        armVnodeWatches()
        setupWorkspaceObserver()
    }

    deinit {
        rescanTask?.cancel()
        for source in vnodeSources {
            source.cancel()
        }
    }

    /// 250ms debounced event coalescing matching Spotlight's `_rescanCoalescer`.
    public func scheduleCoalescedReload() {
        rescanTask?.cancel()
        rescanTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000) // 250ms debouncing window
            guard !Task.isCancelled else { return }
            await self?.reloadApplications()
        }
    }

    public func reloadApplications() {
        self.launchStats = biomeTracker.loadLaunchStats()

        guard let recordClass = NSClassFromString("LSApplicationRecord") else { return }
        let sel = NSSelectorFromString("enumeratorWithOptions:")
        guard let method = class_getClassMethod(object_getClass(recordClass), sel) else { return }

        typealias EnumFunc = @convention(c) (AnyClass, Selector, UInt64) -> NSEnumerator?
        let imp = unsafeBitCast(method_getImplementation(method), to: EnumFunc.self)
        guard let enumerator = imp(recordClass, sel, 0) else { return }

        var freshApps: [String: OmniSpotlightAppItem] = [:]

        for item in enumerator {
            guard let record = item as? NSObject else { continue }
            let r = unsafeBitCast(record, to: _LSApplicationRecordSPI.self)
            guard let bid = r.bundleIdentifier, let url = r.URL, let execURL = r.executableURL else { continue }
            if r.isLaunchProhibited { continue }

            var localizedNames = Set<String>()
            if let primary = r.localizedName { localizedNames.insert(primary) }
            if let locObj = r._localizedName as? NSObject {
                let locSPI = unsafeBitCast(locObj, to: _LSLocalizedStringRecordSPI.self)
                if let dict = locSPI.allStringValues() {
                    localizedNames.formUnion(dict.values)
                }
            }

            var altNames: [String] = []
            if let infoDict = r.infoDictionary as? NSObject {
                let selObj = NSSelectorFromString("objectForKey:ofClass:")
                if infoDict.responds(to: selObj) {
                    typealias DictFunc = @convention(c) (AnyObject, Selector, NSString, AnyClass) -> AnyObject?
                    let dictImp = unsafeBitCast(infoDict.method(for: selObj), to: DictFunc.self)
                    if let altArray = dictImp(infoDict, selObj, "CFBundleAlternateNames" as NSString, NSArray.self) as? [String] {
                        altNames = altArray
                    }
                }
            }

            var schemes: [String] = []
            if let claims = r.claimRecords {
                for claim in claims {
                    let c = unsafeBitCast(claim as AnyObject, to: _LSClaimRecordSPI.self)
                    if let s = c.URLSchemes { schemes.append(contentsOf: s) }
                }
            }

            let path = url.path
            let isRoot = path.hasPrefix("/System/Applications") || 
                         path.hasPrefix("/Applications") ||
                         path.hasPrefix("/System/Volumes/Preboot/Cryptexes/App/System/Applications")

            freshApps[bid] = OmniSpotlightAppItem(
                bundleIdentifier: bid,
                displayName: r.localizedName ?? url.deletingPathExtension().lastPathComponent,
                localizedNames: Array(localizedNames),
                alternateNames: altNames,
                urlSchemes: schemes,
                bundleURL: url,
                executableURL: execURL,
                shortVersion: r.shortVersionString ?? "",
                isRootVolume: isRoot,
                isAppProtectionHidden: false
            )
        }
        self.appsByBundleID = freshApps
    }

    public func searchApplications(query: String) -> [OmniSpotlightAppItem] {
        let lower = query.lowercased()
        return appsByBundleID.values.filter {
            $0.displayName.localizedCaseInsensitiveContains(lower) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(lower) ||
            $0.alternateNames.contains { $0.localizedCaseInsensitiveContains(lower) }
        }
    }

    public func findApplication(bundleID: String) -> OmniSpotlightAppItem? {
        appsByBundleID[bundleID]
    }

    public func getAllApplications() -> [OmniSpotlightAppItem] {
        Array(appsByBundleID.values)
    }

    public func getLaunchStats(for bundleID: String) -> BiomeLaunchStats? {
        launchStats[bundleID]
    }

    // MARK: - Kernel Vnode Watching (Mask 0x27) with 250ms Coalescing

    private func armVnodeWatches() {
        for source in vnodeSources {
            source.cancel()
        }
        vnodeSources.removeAll()

        let watchRoots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
            NSString(string: "~/Applications").expandingTildeInPath
        ]

        for path in watchRoots {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.delete, .write, .extend, .rename],
                queue: DispatchQueue.global(qos: .utility)
            )

            source.setEventHandler { [weak self] in
                guard let self = self else { return }
                Task {
                    await self.scheduleCoalescedReload()
                }
            }

            source.setCancelHandler {
                close(fd)
            }

            source.resume()
            vnodeSources.append(source)
        }
    }

    // MARK: - LaunchServices Workspace Observer

    private func setupWorkspaceObserver() {
        guard let wsClass = NSClassFromString("LSApplicationWorkspace") else { return }
        let defaultSel = NSSelectorFromString("defaultWorkspace")
        guard let defaultWS = (wsClass as AnyObject).perform(defaultSel)?.takeUnretainedValue() else { return }

        let observer = LSWorkspaceListener(onUpdate: { [weak self] in
            guard let self = self else { return }
            Task {
                await self.scheduleCoalescedReload()
            }
        })
        self.workspaceObserver = observer

        let addSel = NSSelectorFromString("addObserver:")
        _ = (defaultWS as AnyObject).perform(addSel, with: observer)
    }
}

private final class LSWorkspaceListener: NSObject, _LSApplicationWorkspaceObserverProtocol, @unchecked Sendable {
    private let onUpdate: @Sendable () -> Void

    init(onUpdate: @escaping @Sendable () -> Void) {
        self.onUpdate = onUpdate
        super.init()
    }

    @objc func applicationsDidInstall(_ apps: [AnyObject]) { onUpdate() }
    @objc func applicationsDidUninstall(_ apps: [AnyObject]) { onUpdate() }
    @objc func applicationsDidUpdateMetadata(_ apps: [AnyObject]) { onUpdate() }
}
