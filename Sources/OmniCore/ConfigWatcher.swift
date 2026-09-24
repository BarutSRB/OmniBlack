import Foundation
import CoreGraphics

/// Event-driven, zero-overhead configuration file monitor for `~/.config/omniblack/config.toml`.
///
/// Features:
/// 1. Dual-layer GCD `DispatchSourceFileSystemObject` monitoring:
///    - File vnode source watching `[.write, .extend, .attrib, .rename, .delete, .revoke]`.
///    - Directory vnode source watching `[.write, .extend, .attrib]` to catch atomic renames & file creations.
/// 2. Atomic editor save resilience (Vim, Neovim, Emacs, VS Code):
///    - Detects inode changes via `stat()` vs `fstat()` comparison.
///    - Cancels stale dispatch sources and seamlessly re-arms on new inodes without leaking descriptors.
/// 3. 100ms Debouncing:
///    - Coalesces rapid multi-event bursts into a single reload cycle using cooperative `DispatchWorkItem`.
/// 4. Asynchronous Reload Pipeline:
///    - Non-blocking background file read & TOML parsing.
///    - Last-Known-Good preservation: invalid TOML or 0-byte transient files log diagnostics without corrupting running state.
///    - Dispatches reloaded config to callers / `@MainActor` without daemon restarts.
/// 5. Swift 6 Strict Concurrency:
///    - Full `@unchecked Sendable` thread safety with internal lock and serial GCD queue.
public final class ConfigWatcher: @unchecked Sendable {
    private let lock = NSLock()
    public let configURL: URL
    public let directoryURL: URL
    public let debounceInterval: DispatchTimeInterval

    // Dispatch Sources and File Descriptors
    private var fileSource: (any DispatchSourceFileSystemObject)?
    private var fileDescriptor: Int32 = -1
    private var fileInode: ino_t = 0

    private var dirSource: (any DispatchSourceFileSystemObject)?
    private var dirDescriptor: Int32 = -1

    // Debouncing
    private var debounceWorkItem: DispatchWorkItem?
    private let queue = DispatchQueue(label: "com.omniblack.configwatcher", qos: .utility)

    // State & Callbacks
    public var onConfigReloaded: (@Sendable (OmniConfig) -> Void)?
    public var onConfigError: (@Sendable (String) -> Void)?
    public private(set) var currentConfig: OmniConfig
    public private(set) var isRunning: Bool = false

    // MARK: - Initialization

    public init(
        configURL: URL = OmniConfig.defaultConfigURL,
        debounceInterval: DispatchTimeInterval = .milliseconds(100)
    ) {
        self.configURL = configURL
        self.directoryURL = configURL.deletingLastPathComponent()
        self.debounceInterval = debounceInterval
        self.currentConfig = OmniConfig.load(from: configURL)
        ensureConfigFileExists()
    }

    deinit {
        stop()
    }

    // MARK: - Directory & File Bootstrapping

    /// Ensures the configuration directory and file exist, writing default config if missing.
    public func ensureConfigFileExists() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: configURL.path) {
            try? OmniConfig.default.save(to: configURL)
        }
    }

    // MARK: - Lifecycle

    /// Starts watching the configuration file and its parent directory.
    public func start() {
        lock.lock()
        defer { lock.unlock() }

        guard !isRunning else { return }
        isRunning = true
        ensureConfigFileExists()

        startDirectoryWatcherLocked()
        startFileWatcherLocked()
    }

    /// Stops watching and releases all open file descriptors and dispatch sources.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard isRunning else { return }
        isRunning = false

        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        stopFileWatcherLocked()
        stopDirectoryWatcherLocked()
    }

    // MARK: - Dispatch Source Setup (Under Lock)

    private func startDirectoryWatcherLocked() {
        guard dirSource == nil else { return }
        let fd = open(directoryURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        self.dirDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .attrib],
            queue: queue
        )

        src.setEventHandler { [weak self] in
            self?.handleFileSystemEvent(fromFile: false)
        }

        src.setCancelHandler { [fd] in
            close(fd)
        }

        self.dirSource = src
        src.resume()
    }

    private func startFileWatcherLocked() {
        guard fileSource == nil else { return }

        let fd = open(configURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            close(fd)
            return
        }

        self.fileDescriptor = fd
        self.fileInode = st.st_ino

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .attrib, .rename, .delete, .revoke],
            queue: queue
        )

        src.setEventHandler { [weak self] in
            self?.handleFileSystemEvent(fromFile: true)
        }

        src.setCancelHandler { [fd] in
            close(fd)
        }

        self.fileSource = src
        src.resume()
    }

    private func stopFileWatcherLocked() {
        if let src = fileSource {
            src.cancel()
            self.fileSource = nil
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
        }
        fileDescriptor = -1
        fileInode = 0
    }

    private func stopDirectoryWatcherLocked() {
        if let src = dirSource {
            src.cancel()
            self.dirSource = nil
        } else if dirDescriptor >= 0 {
            close(dirDescriptor)
        }
        dirDescriptor = -1
    }

    // MARK: - Event Handling & Debouncing

    private func handleFileSystemEvent(fromFile: Bool) {
        queue.async { [weak self] in
            guard let self = self else { return }

            if fromFile {
                self.lock.lock()
                let src = self.fileSource
                self.lock.unlock()

                if let src = src {
                    let data = src.data
                    // If file was deleted, renamed, or revoked, invalidate old source immediately
                    if data.contains(.delete) || data.contains(.rename) || data.contains(.revoke) {
                        self.lock.lock()
                        self.stopFileWatcherLocked()
                        self.lock.unlock()
                    }
                }
            }

            self.lock.lock()
            self.debounceWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.executeDebouncedReload()
            }
            self.debounceWorkItem = item
            self.lock.unlock()

            self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
        }
    }

    // MARK: - Debounced Reload Pipeline

    private func executeDebouncedReload() {
        // 1. Check inode status and re-arm file watcher if needed (atomic save recovery)
        var currentStat = stat()
        let exists = (stat(configURL.path, &currentStat) == 0)

        lock.lock()
        let fd = self.fileDescriptor
        let cachedInode = self.fileInode
        let running = self.isRunning
        lock.unlock()

        guard running else { return }

        if exists {
            if fd < 0 || currentStat.st_ino != cachedInode {
                lock.lock()
                stopFileWatcherLocked()
                startFileWatcherLocked()
                lock.unlock()
            }
        } else {
            // File temporarily absent (transient editor unlink) or deleted by user
            fputs("[i] OmniBlack ConfigWatcher: Config file temporarily absent at \(configURL.path). Retaining active configuration.\n", stderr)
            return
        }

        // 2. Read bytes asynchronously
        guard let data = try? Data(contentsOf: configURL) else {
            fputs("[-] OmniBlack ConfigWatcher: Unable to read \(configURL.path). Retaining active configuration.\n", stderr)
            return
        }

        guard !data.isEmpty else {
            fputs("[i] OmniBlack ConfigWatcher: File is 0 bytes (transient editor write). Retaining active configuration.\n", stderr)
            return
        }

        guard let tomlString = String(data: data, encoding: .utf8) else {
            fputs("[-] OmniBlack ConfigWatcher: File at \(configURL.path) is not valid UTF-8. Retaining active configuration.\n", stderr)
            return
        }

        // 3. Parse TOML with syntax error resilience (Last-Known-Good preservation)
        do {
            let reloaded = try OmniConfig.parseThrowing(toml: tomlString)

            // 4. Update in-memory configuration thread-safely
            lock.lock()
            self.currentConfig = reloaded
            let callback = self.onConfigReloaded
            lock.unlock()

            // 5. Fire notification callback
            callback?(reloaded)
        } catch {
            fputs("[!] OmniBlack ConfigWatcher: Configuration syntax error in \(configURL.path): \(error). Retaining active configuration.\n", stderr)
            lock.lock()
            let errCallback = self.onConfigError
            lock.unlock()
            errCallback?("Configuration syntax error in \(configURL.path): \(error)")
        }
    }

    // MARK: - Synchronous Manual Reload

    /// Forces an immediate manual reload of the configuration from disk.
    @discardableResult
    public func reloadNow() -> OmniConfig {
        guard let data = try? Data(contentsOf: configURL),
              !data.isEmpty,
              let str = String(data: data, encoding: .utf8) else {
            lock.lock()
            let current = self.currentConfig
            lock.unlock()
            return current
        }

        do {
            let reloaded = try OmniConfig.parseThrowing(toml: str)
            lock.lock()
            self.currentConfig = reloaded
            let callback = self.onConfigReloaded
            lock.unlock()

            callback?(reloaded)
            return reloaded
        } catch {
            fputs("[!] OmniBlack ConfigWatcher: Configuration syntax error during reloadNow: \(error). Retaining active configuration.\n", stderr)
            lock.lock()
            let errCallback = self.onConfigError
            let current = self.currentConfig
            lock.unlock()
            errCallback?("Configuration syntax error during reloadNow: \(error)")
            return current
        }
    }
}
