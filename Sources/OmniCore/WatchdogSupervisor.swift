import Foundation
import OmniBridge

// MARK: - Watchdog Data Models

/// Represents the termination outcome of a monitored daemon process.
public enum WatchdogTerminationReason: Sendable, Equatable {
    case cleanExit(code: Int32)
    case abnormalExit(code: Int32)
    case uncaughtSignal(signal: Int32, signalName: String)
    case failedToLaunch(reason: String)

    public var isClean: Bool {
        if case .cleanExit(let code) = self, code == 0 {
            return true
        }
        return false
    }

    public var exitCode: Int32 {
        switch self {
        case .cleanExit(let code), .abnormalExit(let code):
            return code
        case .uncaughtSignal(let sig, _):
            return 128 + sig
        case .failedToLaunch:
            return 1
        }
    }
}

/// Actions taken by the supervisor in response to process lifecycle events.
public enum WatchdogRecoveryAction: Sendable, Equatable {
    case restarted(pid: Int32, attempt: Int)
    case backedOff(delaySeconds: Double, attempt: Int)
    case restoredDock(success: Bool)
    case machPortsRecovered(success: Bool)
    case exhaustedRetries(totalAttempts: Int)
    case cleanExitAcknowledged
}

/// Configuration settings for the OmniBlack watchdog supervisor.
public struct WatchdogConfig: Sendable, Equatable {
    public var daemonPath: String
    public var daemonArguments: [String]
    public var autoRestart: Bool
    public var maxRestarts: Int
    public var restartWindowSeconds: TimeInterval
    public var initialBackoffSeconds: Double
    public var backoffMultiplier: Double
    public var maxBackoffSeconds: Double
    public var restoreDockOnAbnormalExit: Bool
    public var restoreDockOnCleanExit: Bool
    public var dockScriptPath: String?
    public var serviceName: String
    public var dryRun: Bool

    public init(
        daemonPath: String = "",
        daemonArguments: [String] = [],
        autoRestart: Bool = true,
        maxRestarts: Int = 3,
        restartWindowSeconds: TimeInterval = 30.0,
        initialBackoffSeconds: Double = 1.0,
        backoffMultiplier: Double = 2.0,
        maxBackoffSeconds: Double = 8.0,
        restoreDockOnAbnormalExit: Bool = true,
        restoreDockOnCleanExit: Bool = false,
        dockScriptPath: String? = nil,
        serviceName: String = DOCK_SERVICE_NAME,
        dryRun: Bool = false
    ) {
        self.daemonPath = daemonPath
        self.daemonArguments = daemonArguments
        self.autoRestart = autoRestart
        self.maxRestarts = maxRestarts
        self.restartWindowSeconds = restartWindowSeconds
        self.initialBackoffSeconds = initialBackoffSeconds
        self.backoffMultiplier = backoffMultiplier
        self.maxBackoffSeconds = maxBackoffSeconds
        self.restoreDockOnAbnormalExit = restoreDockOnAbnormalExit
        self.restoreDockOnCleanExit = restoreDockOnCleanExit
        self.dockScriptPath = dockScriptPath
        self.serviceName = serviceName
        self.dryRun = dryRun
    }
}

// MARK: - Fail-Safe Recovery Utilities

/// Low-level fail-safe utilities for Mach port recovery and Apple Dock restoration.
public enum FailSafeRecovery: Sendable {

    /// Maps a POSIX signal number to a human-readable identifier.
    public static func signalName(for signalNumber: Int32) -> String {
        switch signalNumber {
        case SIGSEGV: return "SIGSEGV (Segmentation Fault)"
        case SIGBUS:  return "SIGBUS (Bus Error)"
        case SIGABRT: return "SIGABRT (Abort)"
        case SIGILL:  return "SIGILL (Illegal Instruction)"
        case SIGFPE:  return "SIGFPE (Floating Point Exception)"
        case SIGKILL: return "SIGKILL (Killed)"
        case SIGTERM: return "SIGTERM (Terminated)"
        case SIGINT:  return "SIGINT (Interrupt)"
        case SIGHUP:  return "SIGHUP (Hangup)"
        case SIGQUIT: return "SIGQUIT (Quit)"
        case SIGTRAP: return "SIGTRAP (Trace/BPT trap)"
        default:      return "Signal \(signalNumber)"
        }
    }

    /// Probes the Mach bootstrap namespace for the specified service.
    public static func probeMachService(_ serviceName: String = DOCK_SERVICE_NAME) -> kern_return_t {
        return OmniBridge_ProbeMachService(serviceName, nil)
    }

    /// Recovers and cleanly deallocates Mach bootstrap registration or dead name references.
    ///
    /// Guarantees that all dead-name user reference counts are reduced to zero,
    /// preventing kernel Mach port leaks on daemon crash.
    @discardableResult
    public static func recoverMachPort(_ serviceName: String? = DOCK_SERVICE_NAME, port: mach_port_t = 0) -> kern_return_t {
        return OmniBridge_RecoverMachPort(serviceName, port)
    }

    /// Allocates an ephemeral receive port for kernel dead-name notification receipt.
    public static func allocateNotificationPort() -> mach_port_t {
        return OmniBridge_AllocateReceivePort()
    }

    /// Deallocates an ephemeral notification receive port.
    @discardableResult
    public static func deallocateNotificationPort(_ port: mach_port_t) -> kern_return_t {
        return OmniBridge_DeallocateReceivePort(port)
    }

    /// Requests a dead-name notification on the target Mach port.
    @discardableResult
    public static func requestDeadNameNotification(targetPort: mach_port_t, notifyPort: mach_port_t) -> kern_return_t {
        return OmniBridge_RequestDeadNameNotification(targetPort, notifyPort, nil)
    }

    /// Drains a dead-name notification from the notification receive port.
    ///
    /// Returns the dead port name if a MACH_NOTIFY_DEAD_NAME message was received.
    public static func drainDeadNameNotification(notifyPort: mach_port_t, timeoutMs: UInt32 = 50) -> mach_port_t? {
        var deadPort: mach_port_t = 0
        let kr = OmniBridge_ReceiveDeadNameNotification(notifyPort, timeoutMs, &deadPort)
        return (kr == KERN_SUCCESS && deadPort != 0) ? deadPort : nil
    }

    /// Fully cleans stale bootstrap registrations and all local dead names for a given service.
    @discardableResult
    public static func cleanBootstrapNamespace(_ serviceName: String = DOCK_SERVICE_NAME) -> kern_return_t {
        return OmniBridge_RecoverMachPort(serviceName, 0)
    }

    /// Executes restoration of Apple's native Dock.app to prevent display lockout.
    ///
    /// Tries the provided script path first; if unavailable, falls back to direct
    /// launchctl bootstrap and open -a commands.
    @discardableResult
    public static func restoreAppleDock(scriptPath: String? = nil, dryRun: Bool = false) -> Bool {
        if dryRun {
            return true
        }

        // 1. Try script invocation if provided and executable
        if let script = scriptPath, FileManager.default.isExecutableFile(atPath: script) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: script)
            proc.arguments = ["restore"]
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    return true
                }
            } catch {
                // Fall back to native recovery below
            }
        }

        // 2. Also search for scripts/dock_unload.sh relative to repo/app/executable
        let currentExec = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let execDir = (currentExec as NSString).deletingLastPathComponent
        let candidates = [
            "./scripts/dock_unload.sh",
            "../scripts/dock_unload.sh",
            (execDir as NSString).appendingPathComponent("../share/omniblack/dock_unload.sh"),
            (execDir as NSString).appendingPathComponent("../../scripts/dock_unload.sh"),
            "/usr/local/share/omniblack/dock_unload.sh"
        ]
        for candidate in candidates {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: candidate)
                proc.arguments = ["restore"]
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        return true
                    }
                }
            }
        }

        // 3. Fallback: Native system commands to re-enable and bootstrap Dock
        var restored = false
        let uid = getuid()
        let serviceName = "gui/\(uid)/com.apple.Dock.agent"
        let dockPlist = "/System/Library/LaunchAgents/com.apple.Dock.plist"

        let enableProc = Process()
        enableProc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        enableProc.arguments = ["enable", serviceName]
        if (try? enableProc.run()) != nil {
            enableProc.waitUntilExit()
        }

        let bootstrapProc = Process()
        bootstrapProc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        bootstrapProc.arguments = ["bootstrap", "gui/\(uid)", dockPlist]
        if (try? bootstrapProc.run()) != nil {
            bootstrapProc.waitUntilExit()
            if bootstrapProc.terminationStatus == 0 {
                restored = true
            }
        }

        let openProc = Process()
        openProc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        openProc.arguments = ["-a", "/System/Library/CoreServices/Dock.app"]
        if (try? openProc.run()) != nil {
            openProc.waitUntilExit()
            if openProc.terminationStatus == 0 {
                restored = true
            }
        }

        return restored
    }
}

// MARK: - WatchdogSupervisor Actor

/// Resilient supervisor actor that monitors `omniblackd`, manages lifecycle transitions,
/// catches abnormal crashes, recovers Mach ports, and guarantees Apple Dock restoration.
public actor WatchdogSupervisor {
    public private(set) var config: WatchdogConfig
    public private(set) var restartTimestamps: [Date] = []
    public private(set) var recoveryHistory: [WatchdogRecoveryAction] = []
    public private(set) var lastTerminationReason: WatchdogTerminationReason? = nil
    public private(set) var isShuttingDown: Bool = false
    public private(set) var currentChildPID: pid_t = 0

    // Monitored Mach Ports for Dead-Name Tracking
    public private(set) var monitoredServicePort: mach_port_t = 0
    public private(set) var deadNameNotifyPort: mach_port_t = 0

    private var activeProcess: Process? = nil
    private var activeSleepTask: Task<Void, Error>? = nil

    public init(config: WatchdogConfig = WatchdogConfig()) {
        self.config = config
    }

    /// Updates the configuration settings.
    public func updateConfig(_ newConfig: WatchdogConfig) {
        self.config = newConfig
    }

    /// Returns the current recovery action history.
    public func getRecoveryHistory() -> [WatchdogRecoveryAction] {
        return recoveryHistory
    }

    /// Returns the current restart timestamps.
    public func getRestartTimestamps() -> [Date] {
        return restartTimestamps
    }

    /// Returns whether clean shutdown has been initiated.
    public func isShutdownRequested() -> Bool {
        return isShuttingDown
    }

    /// Calculates the exponential backoff delay in seconds for a given attempt index.
    ///
    /// - Parameter attempt: The 1-based restart attempt index.
    /// - Returns: Delay in seconds clamped to maxBackoffSeconds. Returns 0.0 for attempt <= 0 or if backoff is disabled.
    public func backoffDelay(forAttempt attempt: Int) -> Double {
        guard attempt > 0 else { return 0.0 }
        guard config.initialBackoffSeconds > 0 && config.maxBackoffSeconds > 0 else { return 0.0 }
        let exponent = Double(attempt - 1)
        let rawDelay = config.initialBackoffSeconds * pow(config.backoffMultiplier, exponent)
        return max(0.0, min(config.maxBackoffSeconds, rawDelay))
    }

    /// Arms dead-name notification monitoring for the target Mach service.
    @discardableResult
    public func armMachPortMonitoring() -> Bool {
        // In dryRun mode, avoid probing or mutating system bootstrap services (e.g. host Dock)
        if config.dryRun {
            return true
        }

        // 1. Allocate notification port if not yet held
        if deadNameNotifyPort == 0 {
            deadNameNotifyPort = FailSafeRecovery.allocateNotificationPort()
            guard deadNameNotifyPort != 0 else { return false }
        }

        // 2. Look up daemon send right if not yet held
        if monitoredServicePort == 0 {
            var port: mach_port_t = 0
            let kr = OmniBridge_ProbeMachService(config.serviceName, &port)
            if kr == KERN_SUCCESS && port != 0 {
                monitoredServicePort = port
            } else {
                // Roll back allocated notification port on probe failure
                disarmMachPortMonitoring()
                return false
            }
        }

        // 3. Register for dead name notification
        let kr = FailSafeRecovery.requestDeadNameNotification(
            targetPort: monitoredServicePort,
            notifyPort: deadNameNotifyPort
        )
        guard kr == KERN_SUCCESS else {
            // Roll back on registration failure
            disarmMachPortMonitoring()
            return false
        }
        return true
    }

    /// Disarms Mach port monitoring and cleans up allocated receive ports.
    @discardableResult
    public func disarmMachPortMonitoring() -> Bool {
        // 1. Atomically snapshot and reset handles so subsequent or concurrent calls see 0
        let notifyPort = self.deadNameNotifyPort
        self.deadNameNotifyPort = 0

        let servicePort = self.monitoredServicePort
        self.monitoredServicePort = 0

        guard notifyPort != 0 || servicePort != 0 else {
            return false
        }

        // 2. Drain any pending dead-name notification before destroying receive right
        var drainedDeadPort: mach_port_t = 0
        if notifyPort != 0 {
            if let dead = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyPort, timeoutMs: 0) {
                drainedDeadPort = dead
            }
            FailSafeRecovery.deallocateNotificationPort(notifyPort)
        }

        // 3. If a dead port was drained from the notification, recover/clear it
        if drainedDeadPort != 0 {
            FailSafeRecovery.recoverMachPort(nil, port: drainedDeadPort)
        }

        // 4. Clean monitoredServicePort ONLY if it was not already cleaned as drainedDeadPort
        if servicePort != 0 && servicePort != drainedDeadPort {
            FailSafeRecovery.recoverMachPort(nil, port: servicePort)
        }

        return true
    }

    /// Spawns a new instance of `omniblackd` and returns the process handle.
    public func spawnDaemon() throws -> Process {
        let path = config.daemonPath.isEmpty ? resolveDefaultDaemonPath() : config.daemonPath
        guard !path.isEmpty && FileManager.default.isExecutableFile(atPath: path) else {
            throw OmniError.invalidConnection
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = config.daemonArguments

        try proc.run()
        self.activeProcess = proc
        self.currentChildPID = proc.processIdentifier
        return proc
    }

    /// Superintends a given `Process` until termination and evaluates its exit status.
    public func superviseProcess(_ proc: Process) async -> WatchdogTerminationReason {
        self.activeProcess = proc
        self.currentChildPID = proc.processIdentifier

        // Await process termination asynchronously so the actor remains responsive
        if proc.isRunning {
            await withCheckedContinuation { continuation in
                proc.terminationHandler = { _ in
                    continuation.resume()
                }
            }
        }

        let exitCode = proc.terminationStatus
        let termReason = proc.terminationReason

        let reason: WatchdogTerminationReason
        if self.isShuttingDown && (termReason == .uncaughtSignal && (exitCode == SIGINT || exitCode == SIGTERM)) {
            // Process terminated as part of requested supervisor shutdown
            reason = .cleanExit(code: 0)
        } else if termReason == .uncaughtSignal {
            let sigName = FailSafeRecovery.signalName(for: exitCode)
            reason = .uncaughtSignal(signal: exitCode, signalName: sigName)
        } else if exitCode == 0 {
            reason = .cleanExit(code: 0)
        } else {
            reason = .abnormalExit(code: exitCode)
        }

        self.lastTerminationReason = reason
        self.activeProcess = nil
        self.currentChildPID = 0
        return reason
    }

    /// Monitors an external process by PID until it exits.
    public func monitorPID(_ pid: pid_t) async -> WatchdogTerminationReason {
        self.currentChildPID = pid

        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "org.omniblack.watchdog.pid.\(pid)")
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)

            source.setEventHandler {
                source.cancel()
                var status: Int32 = 0
                let waitRes = waitpid(pid, &status, WNOHANG)

                let reason: WatchdogTerminationReason
                if waitRes > 0 {
                    // Check if exited or signaled
                    let isSignaled = ((status & 0x7f) != 0)
                    if isSignaled {
                        let sig = status & 0x7f
                        reason = .uncaughtSignal(signal: sig, signalName: FailSafeRecovery.signalName(for: sig))
                    } else {
                        let code = (status >> 8) & 0xff
                        reason = (code == 0) ? .cleanExit(code: 0) : .abnormalExit(code: code)
                    }
                } else {
                    // Process exited
                    reason = .cleanExit(code: 0)
                }
                continuation.resume(returning: reason)
            }

            source.setCancelHandler {
                // Cleanup source
            }

            source.resume()
        }
    }

    /// Handles a process termination event by applying recovery actions.
    ///
    /// - Parameter reason: The termination reason detected.
    /// - Returns: True if an auto-restart was executed; false if execution should stop.
    @discardableResult
    public func handleTermination(_ reason: WatchdogTerminationReason) async -> Bool {
        // Step 0. Atomically disarm Mach port monitoring and drain dead-name notifications
        disarmMachPortMonitoring()

        // Step 1. Recover Mach Ports & Clean Bootstrap Namespace
        let machStatus: kern_return_t
        if !config.dryRun {
            machStatus = FailSafeRecovery.cleanBootstrapNamespace(config.serviceName)
        } else {
            machStatus = KERN_SUCCESS
        }
        recoveryHistory.append(.machPortsRecovered(success: machStatus == KERN_SUCCESS))

        if reason.isClean {
            recoveryHistory.append(.cleanExitAcknowledged)
            if config.restoreDockOnCleanExit {
                let restored = FailSafeRecovery.restoreAppleDock(scriptPath: config.dockScriptPath, dryRun: config.dryRun)
                recoveryHistory.append(.restoredDock(success: restored))
            }
            return false
        }

        // Abnormal termination: Step 2. Check auto-restart eligibility with exponential backoff
        if config.autoRestart && !isShuttingDown {
            let now = Date()
            pruneOldRestartTimestamps(relativeTo: now)

            if restartTimestamps.count < config.maxRestarts {
                restartTimestamps.append(now)
                let attempt = restartTimestamps.count

                let delay = backoffDelay(forAttempt: attempt)
                if delay > 0 {
                    recoveryHistory.append(.backedOff(delaySeconds: delay, attempt: attempt))
                    let sleepTask = Task {
                        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    }
                    self.activeSleepTask = sleepTask

                    do {
                        try await withTaskCancellationHandler {
                            try await sleepTask.value
                        } onCancel: {
                            sleepTask.cancel()
                        }
                        self.activeSleepTask = nil
                    } catch {
                        self.activeSleepTask = nil
                        return false
                    }
                }

                // Guard against clean shutdown requested during the sleep duration
                guard !isShuttingDown else {
                    return false
                }

                do {
                    let newProc = try spawnDaemon()
                    recoveryHistory.append(.restarted(pid: newProc.processIdentifier, attempt: attempt))
                    self.armMachPortMonitoring()
                    return true
                } catch {
                    // If spawning failed, drop to dock restoration
                }
            } else {
                recoveryHistory.append(.exhaustedRetries(totalAttempts: restartTimestamps.count))
            }
        }

        // Step 3. Restore Apple Dock if needed
        if config.restoreDockOnAbnormalExit {
            let restored = FailSafeRecovery.restoreAppleDock(scriptPath: config.dockScriptPath, dryRun: config.dryRun)
            recoveryHistory.append(.restoredDock(success: restored))
        }

        return false
    }

    /// Forwards a signal (e.g. SIGINT or SIGTERM) to the child daemon if running.
    public func forwardSignal(_ sig: Int32) {
        if currentChildPID > 0 {
            kill(currentChildPID, sig)
        }
    }

    /// Initiates clean shutdown of the supervisor, disabling auto-restart on exit.
    public func requestCleanShutdown() {
        self.isShuttingDown = true
        activeSleepTask?.cancel()
        activeSleepTask = nil
        disarmMachPortMonitoring()
        if currentChildPID > 0 {
            kill(currentChildPID, SIGINT)
        }
    }

    /// Runs the primary supervisor loop, spawning and guarding the daemon until clean shutdown.
    public func runSupervisorLoop() async -> Int32 {
        guard !isShuttingDown && !Task.isCancelled else { return 0 }

        do {
            var currentProc = try spawnDaemon()
            armMachPortMonitoring()

            while !isShuttingDown && !Task.isCancelled {
                let reason = await superviseProcess(currentProc)

                if reason.isClean || isShuttingDown || Task.isCancelled {
                    _ = await handleTermination(reason)
                    disarmMachPortMonitoring()
                    return 0
                }

                let restarted = await handleTermination(reason)
                if !restarted {
                    disarmMachPortMonitoring()
                    if isShuttingDown || Task.isCancelled {
                        return 0
                    }
                    return reason.exitCode
                }

                // handleTermination already spawned the replacement daemon in self.activeProcess
                guard let nextProc = self.activeProcess else {
                    disarmMachPortMonitoring()
                    if isShuttingDown || Task.isCancelled {
                        return 0
                    }
                    return reason.exitCode
                }
                currentProc = nextProc
            }
            disarmMachPortMonitoring()
            return 0
        } catch {
            let failReason = WatchdogTerminationReason.failedToLaunch(reason: "\(error)")
            _ = await handleTermination(failReason)
            disarmMachPortMonitoring()
            return 1
        }
    }

    // MARK: - Private Helpers

    private func pruneOldRestartTimestamps(relativeTo now: Date) {
        let cutoff = now.addingTimeInterval(-config.restartWindowSeconds)
        restartTimestamps = restartTimestamps.filter { $0 > cutoff }
    }

    private func resolveDefaultDaemonPath() -> String {
        // Look in directory of current executable
        let currentExec = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let currentDir = (currentExec as NSString).deletingLastPathComponent
        let localCandidate = (currentDir as NSString).appendingPathComponent("omniblackd")
        if FileManager.default.isExecutableFile(atPath: localCandidate) {
            return localCandidate
        }

        // Look in standard system paths
        let systemCandidates = [
            "/usr/local/bin/omniblackd",
            ".build/release/omniblackd",
            ".build/debug/omniblackd",
            ".build/arm64-apple-macosx/release/omniblackd",
            ".build/arm64-apple-macosx/debug/omniblackd"
        ]
        for c in systemCandidates {
            if FileManager.default.isExecutableFile(atPath: c) {
                return c
            }
        }
        return ""
    }
}
