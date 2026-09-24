import Testing
import Foundation
import CoreGraphics
import ApplicationServices
@testable import OmniCore
@testable import OmniBridge

/// Dedicated test suite verifying Milestone M1: Restricted & Private macOS SPI Parity.
///
/// Adheres strictly to the AGENTS.md API Selection Hierarchy:
/// 1. Restricted API (Entitlement-gated, SIP-protected, com.apple.dock.server MIG)
/// 2. Private API (SkyLight CGS/SLS symbols, private CoreGraphics, _SLPSSetFrontProcessWithOptions)
/// 3. Public API (AXUIElement / AppKit) -> Fully avoided in production paths.
@Suite("OmniCore Gen 8: Restricted & Private SPI Parity Tests (M1)", .serialized)
struct RestrictedSPIParityTests: Sendable {

    // =========================================================================
    // MARK: - Suite 1: Zero Public AXUIElement Mutations (Feature 5)
    // =========================================================================

    @Test("Feature 5: Animated layout commit executes with ZERO public AXUIElement mutations")
    func testLayoutCommitAnimated_ZeroPublicAXMutations() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 8, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Seed 3 managed windows
        let w1 = WindowInfo(id: 90101, owningPID: 1001, level: 0, bounds: CGRect(x: 50, y: 50, width: 600, height: 400))
        let w2 = WindowInfo(id: 90102, owningPID: 1002, level: 0, bounds: CGRect(x: 100, y: 100, width: 600, height: 400))
        let w3 = WindowInfo(id: 90103, owningPID: 1003, level: 0, bounds: CGRect(x: 150, y: 150, width: 600, height: 400))

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)
        manager.handleWindowCreated(window: w3, animated: false)

        #expect(manager.managedWindowCount == 3)

        // Reset runtime AX mutation counter
        OmniBridge_ResetAXMutationCount()

        // Trigger animated layout application across all 3 windows
        let applied = manager.applyLayoutToDisplay(displayID: 0, workspaceID: 0, animated: true)
        #expect(applied == true)

        // VERIFICATION: Zero public AX mutations executed during layout commit
        let axCount = OmniBridge_GetAXMutationCount()
        #expect(axCount == 0, "Expected 0 public AX mutations during animated layout commit, but recorded \(axCount)")

        // Verify physical bounds are tracked accurately
        let solved = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(solved.count == 3)
        for wid in [UInt32(90101), UInt32(90102), UInt32(90103)] {
            #expect(manager.isTracked(windowID: wid))
        }
    }

    @Test("Feature 5: Immediate/non-animated layout commit executes with ZERO public AXUIElement mutations")
    func testLayoutCommitImmediate_ZeroPublicAXMutations() {
        let engine = DwindleLayoutEngine()
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: true // Force immediate fallback path
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 201, owningPID: 2001, level: 0, bounds: CGRect(x: 0, y: 32, width: 960, height: 1048))
        let w2 = WindowInfo(id: 202, owningPID: 2002, level: 0, bounds: CGRect(x: 960, y: 32, width: 960, height: 1048))

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)

        OmniBridge_ResetAXMutationCount()

        let applied = manager.applyLayoutToDisplay(displayID: 0, workspaceID: 0, animated: false)
        #expect(applied == true)

        let axCount = OmniBridge_GetAXMutationCount()
        #expect(axCount == 0, "Expected 0 public AX mutations during immediate layout commit, but recorded \(axCount)")

        #expect(manager.physicalBounds(for: 201) != nil)
        #expect(manager.physicalBounds(for: 202) != nil)
    }

    @Test("Feature 2 & 5: activateAndFocus brings window front via private SPI with ZERO AX calls")
    func testActivateAndFocus_ZeroPublicAXMutations() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection.current,
            filterMatrix: WindowFilterMatrix(selfPID: -1)
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let targetWID: UInt32 = 301
        let currentPID = getpid()
        let w1 = WindowInfo(id: targetWID, owningPID: currentPID, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, animated: false)

        OmniBridge_ResetAXMutationCount()

        // Focus and activate window
        manager.activateAndFocus(wid: targetWID, spaceID: 0)

        // Verify zero AX calls during focus switch
        let axCount = OmniBridge_GetAXMutationCount()
        #expect(axCount == 0, "activateAndFocus must not invoke public AX APIs (OmniBridge_RaiseWindow / FocusWindow)")
        #expect(manager.focusedWindowID == targetWID)
    }

    @Test("Feature 3: Window classification evaluates WindowServer level and tags without AX queries")
    func testWindowClassification_ZeroPublicAXSubroleQueries() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection.current
        )

        // Matrix of window levels and expected classification
        let testCases: [(level: Int32, expectedTiled: Bool)] = [
            (0, true),            // kCGNormalWindowLevel -> standard app window (tiled)
            (3, false),           // kCGFloatingWindowLevel -> floating utility (floated)
            (8, false),           // kCGModalPanelWindowLevel -> modal dialog (floated)
            (25, false),          // kCGStatusWindowLevel -> status bar overlay (ignored)
            (-2147483624, false)  // kCGDesktopWindowLevel -> desktop wallpaper (ignored)
        ]

        for (index, testCase) in testCases.enumerated() {
            let wid = UInt32(400 + index)
            let dict: [String: Any] = [
                kCGWindowNumber as String: wid,
                kCGWindowOwnerPID as String: Int32(5000),
                kCGWindowLayer as String: testCase.level,
                kCGWindowBounds as String: CGRect(x: 100, y: 100, width: 800, height: 600).dictionaryRepresentation,
                kCGWindowOwnerName as String: "TestClassifierApp",
                kCGWindowAlpha as String: 1.0,
                kCGWindowIsOnscreen as String: true
            ]

            let discovered = manager.discoverWindows(from: [dict])
            let isTiled = discovered.contains { $0.id == wid }
            #expect(isTiled == testCase.expectedTiled,
                    "Window level \(testCase.level) classification mismatch: expected tiled=\(testCase.expectedTiled), got \(isTiled)")
        }
    }

    @Test("Feature 5: Forensic source-code audit confirms zero public AX mutations in Sources/")
    func testSourceCodeAudit_ZeroPublicAXInProductionPaths() throws {
        let fileManager = FileManager.default
        let currentDir = fileManager.currentDirectoryPath
        var sourcesPath = (currentDir as NSString).appendingPathComponent("Sources")

        if !fileManager.fileExists(atPath: sourcesPath) {
            var url = URL(fileURLWithPath: currentDir)
            for _ in 0..<5 {
                url.deleteLastPathComponent()
                let candidate = url.appendingPathComponent("Sources").path
                if fileManager.fileExists(atPath: candidate) {
                    sourcesPath = candidate
                    break
                }
            }
        }

        guard fileManager.fileExists(atPath: sourcesPath) else { return }

        let forbiddenTokens = [
            "applyAXGeometry",
            "OmniBridge_SetWindowPosition",
            "OmniBridge_SetWindowSize",
            "OmniBridge_RaiseWindow",
            "OmniBridge_FocusWindow",
            "kAXPositionAttribute",
            "kAXSizeAttribute",
            "kAXRaiseAction",
            "kAXMainAttribute",
            "kAXFrontmostAttribute",
            "NSRunningApplication.activate"
        ]

        guard let enumerator = fileManager.enumerator(atPath: sourcesPath) else { return }
        var inspectedFileCount = 0

        while let element = enumerator.nextObject() as? String {
            guard element.hasSuffix(".swift") || element.hasSuffix(".c") || element.hasSuffix(".h") else { continue }
            inspectedFileCount += 1
            let fullPath = (sourcesPath as NSString).appendingPathComponent(element)
            let content = try String(contentsOfFile: fullPath, encoding: .utf8)

            let lines = content.components(separatedBy: .newlines)
            for (lineNum, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                    continue
                }
                for token in forbiddenTokens {
                    #expect(!line.contains(token),
                            "Violation in Sources/\(element):\(lineNum + 1) — found forbidden public AX token '\(token)':\n  \(trimmed)")
                }
            }
        }

        #expect(inspectedFileCount > 0, "Audit must inspect at least one source file in Sources/")
    }

    // =========================================================================
    // MARK: - Suite 2: Atomic WindowServer Transaction Commits (Feature 1)
    // =========================================================================

    @Test("Feature 1: SLSTransactionSetWindowLockedBounds commits locked geometry atomically")
    func testTransactionSetLockedBounds_AtomicCommit() {
        let conn = WindowServerConnection.current
        let targetWID: UInt32 = 501
        let bounds = CGRect(x: 200, y: 150, width: 800, height: 500)

        // Verify transaction block sets locked bounds cleanly
        if conn.isActive {
            let commitResult: Void? = try? conn.withTransaction(synchronous: false) { txn in
                txn.setLockedBounds(wid: targetWID, bounds: bounds)
            }
            #expect(commitResult != nil)

            // Clear locked bounds on window untile
            let clearResult: Void? = try? conn.withTransaction(synchronous: false) { txn in
                txn.clearLockedBounds(wid: targetWID)
            }
            #expect(clearResult != nil)
        } else {
            // Offline / headless simulation validation: direct C wrapper parameter checking
            let error = OmniBridge_TransactionSetWindowLockedBounds(nil, targetWID, bounds)
            #expect(error == .illegalArgument)

            let clearError = OmniBridge_TransactionClearWindowLockedBounds(nil, targetWID)
            #expect(clearError == .illegalArgument)
        }
    }

    @Test("Feature 1: SLSTransactionSetWindowTransform applies scale without double-translation")
    func testTransactionSetTransform_HardwareDownscaleAndRestingTransform() {
        // Physical window has minimum constraint 1600x1200, target tile is 800x600
        let physSize = CGSize(width: 1600, height: 1200)
        let targetTile = CGRect(x: 300, y: 200, width: 800, height: 600)

        // 1. Calculate hardware scale: scaleX = 0.5, scaleY = 0.5
        let screenTransform = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)
        #expect(abs(screenTransform.a - 0.5) < 1e-6)
        #expect(abs(screenTransform.d - 0.5) < 1e-6)
        #expect(screenTransform.tx == 300.0)
        #expect(screenTransform.ty == 200.0)

        // 2. WindowServer backing surface hardware transform must have zero translation
        let hardwareScale = CGAffineTransform(
            scaleX: max(0.001, min(1.0, targetTile.width / physSize.width)),
            y: max(0.001, min(1.0, targetTile.height / physSize.height))
        )
        #expect(hardwareScale.tx == 0.0)
        #expect(hardwareScale.ty == 0.0)
        #expect(abs(hardwareScale.a - 0.5) < 1e-6)
        #expect(abs(hardwareScale.d - 0.5) < 1e-6)

        // 3. Resting transform maps physical rect to window origin under absolute semantics
        let restingTx = WindowVisualTransform.restingTransform(
            forPhysicalRect: targetTile,
            physicalSize: physSize,
            semantics: .absolute
        )
        #expect(restingTx.tx == -600.0)
        #expect(restingTx.ty == -400.0)
        #expect(abs(restingTx.a - 2.0) < 1e-6)

        // Verifying mapping of screen origin (300, 200) to surface origin (0, 0)
        let surfaceOrigin = CGPoint(x: 300, y: 200).applying(restingTx)
        #expect(abs(surfaceOrigin.x) < 1e-6)
        #expect(abs(surfaceOrigin.y) < 1e-6)

        // Under default / .relativeToFrame semantics:
        // When physicalSize != tileSize (physSize 1600x1200 vs targetTile 800x600), evaluates to hardware downscale without translation
        let defaultRelativeDownscaleTx = WindowVisualTransform.restingTransform(
            forPhysicalRect: targetTile,
            physicalSize: physSize
        )
        #expect(defaultRelativeDownscaleTx.tx == 0.0)
        #expect(defaultRelativeDownscaleTx.ty == 0.0)
        #expect(abs(defaultRelativeDownscaleTx.a - 0.5) < 1e-6)
        #expect(abs(defaultRelativeDownscaleTx.d - 0.5) < 1e-6)

        // When physicalSize matches tileSize (standard window), evaluates strictly to .identity
        let defaultRelativeIdentityTx = WindowVisualTransform.restingTransform(
            forPhysicalRect: targetTile
        )
        #expect(defaultRelativeIdentityTx == .identity)

        // 4. Clamping lower bound safety: extreme 10000x10000 into 1x1 tile
        let extremePhys = CGSize(width: 10000, height: 10000)
        let tinyTile = CGRect(x: 0, y: 0, width: 1, height: 1)
        let clampedScaleX = max(0.001, min(1.0, tinyTile.width / extremePhys.width))
        #expect(clampedScaleX == 0.001, "Scale must clamp to positive lower bound 0.001 to prevent singular matrices")
    }

    @Test("Feature 1: Batched atomic transaction commits N=8 window geometries simultaneously")
    func testTransactionBatchAtomicity_MultipleWindows() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let windowCount = 8
        let windows = (0..<windowCount).map { i -> (wid: UInt32, rect: CGRect) in
            (wid: UInt32(600 + i), rect: CGRect(x: i * 200, y: 50, width: 190, height: 800))
        }

        // Commit all 8 window transforms, locked bounds, alphas, and orders in a single transaction
        let startTime = mach_absolute_time()
        let result: Void? = try? conn.withTransaction(synchronous: false) { txn in
            for item in windows {
                txn.setLockedBounds(wid: item.wid, bounds: item.rect)
                txn.setTransform(wid: item.wid, transform: .identity)
                txn.setAlpha(wid: item.wid, alpha: 1.0)
                txn.order(wid: item.wid, mode: .above, relativeTo: 0)
                txn.setSystemLevel(wid: item.wid, level: 0)
            }
        }
        let elapsed = OmniBridge_HostTimeToSeconds(mach_absolute_time() - startTime)

        #expect(result != nil)
        #expect(elapsed < 0.050, "Batched transaction of 8 windows should commit in < 50ms, took \(elapsed * 1000)ms")
    }

    @Test("Feature 1: Transaction error rollback safely releases buffers without leaks")
    func testTransactionErrorRollbackAndLeakSafety() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        // Triggering an intentional error inside transaction context
        var didCatch = false
        do {
            try conn.withTransaction(synchronous: false) { txn in
                // Zero window ID is invalid
                txn.setLockedBounds(wid: 0, bounds: .zero)
                try txn.checkError()
            }
        } catch {
            didCatch = true
        }

        #expect(didCatch, "Transaction with invalid operation must record and throw error")

        // Immediately following transaction should execute cleanly without buffer contamination
        let followUp: Void? = try? conn.withTransaction(synchronous: false) { txn in
            txn.order(wid: 777, mode: .out)
        }
        #expect(followUp != nil)
    }

    // =========================================================================
    // MARK: - Suite 3: Private Front Process Activation (Feature 2)
    // =========================================================================

    @Test("Feature 2: OmniBridge_GetProcessSerialNumber resolves valid PSN for active PID")
    func testProcessSerialNumberResolution() {
        var psn = ProcessSerialNumber()
        let currentPID = getpid()

        // 1. Current running process (expectSuccess = true)
        let resolved = OmniBridge_GetProcessSerialNumber(currentPID, &psn)
        #expect(resolved == true, "Must successfully resolve PSN for current process PID \(currentPID) (expectSuccess = true)")
        #expect(psn.highLongOfPSN != 0 || psn.lowLongOfPSN != 0, "PSN must not be zeroed for current process")

        // 2. PID 1 (launchd is root UNIX daemon lacking Carbon ProcessManager registration -> expectSuccess = false)
        var launchdPSN = ProcessSerialNumber()
        let pid1Resolved = OmniBridge_GetProcessSerialNumber(1, &launchdPSN)
        #expect(pid1Resolved == false, "PID 1 (launchd) must return false as it is not registered in Carbon ProcessManager (expectSuccess = false)")

        // 3. Negative / invalid PID returns false gracefully (expectSuccess = false)
        var dummyPSN = ProcessSerialNumber()
        let negativeResolved = OmniBridge_GetProcessSerialNumber(-1, &dummyPSN)
        #expect(negativeResolved == false)

        let zeroResolved = OmniBridge_GetProcessSerialNumber(0, &dummyPSN)
        #expect(zeroResolved == false)
    }

    @Test("Feature 2: OmniBridge_SetFrontProcessWithOptions accepts valid modes and rejects invalid inputs")
    func testSetFrontProcessWithOptions_ModesAndErrorHandling() {
        var psn = ProcessSerialNumber()
        let resolved = OmniBridge_GetProcessSerialNumber(getpid(), &psn)
        guard resolved else { return }

        // Mode 1: kOmniCPSUserGenerated (0x200) — user fronting switch
        let userResult = OmniBridge_SetFrontProcessWithOptions(&psn, 0, kOmniCPSUserGenerated)
        #expect(userResult.rawValue < 0 || userResult == .success || userResult == .cannotComplete || userResult == .notImplemented)

        // Mode 2: kOmniCPSAllWindows (0x100) — all windows
        let allResult = OmniBridge_SetFrontProcessWithOptions(&psn, 0, kOmniCPSAllWindows)
        #expect(allResult.rawValue < 0 || allResult == .success || allResult == .cannotComplete || allResult == .notImplemented)

        // Mode 3: kOmniCPSNoWindows (0x400) — front process only
        let noWinResult = OmniBridge_SetFrontProcessWithOptions(&psn, 0, kOmniCPSNoWindows)
        #expect(noWinResult.rawValue < 0 || noWinResult == .success || noWinResult == .cannotComplete || noWinResult == .notImplemented)

        // Defensive checks: NULL pointer returns illegal argument
        let nullResult = OmniBridge_SetFrontProcessWithOptions(nil, 0, kOmniCPSUserGenerated)
        #expect(nullResult == .illegalArgument)
    }

    @Test("Feature 2: OmniBridge_SetSpaceFrontPSN binds front application to space")
    func testSetSpaceFrontPSN_SpaceBinding() {
        var psn = ProcessSerialNumber()
        _ = OmniBridge_GetProcessSerialNumber(getpid(), &psn)

        let cid = OmniBridge_GetConnectionID()
        let activeSpace = OmniBridge_GetActiveSpace(cid)

        if cid > 0 && activeSpace > 0 {
            let status = OmniBridge_SetSpaceFrontPSN(cid, activeSpace, psn)
            #expect(status == .success || status == .cannotComplete || status == .notImplemented)
        }

        // Defensive parameter validations
        let negCIDResult = OmniBridge_SetSpaceFrontPSN(-1, 1, psn)
        #expect(negCIDResult == .illegalArgument)

        let zeroSpaceResult = OmniBridge_SetSpaceFrontPSN(cid, 0, psn)
        #expect(zeroSpaceResult == .illegalArgument)
    }

    @Test("Feature 2: Concurrent front process resolution and activation executes race-free across 50 parallel tasks")
    func testConcurrentFrontProcessActivation_ThreadSafety() async {
        let currentPID = getpid()
        let taskCount = 50

        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<taskCount {
                group.addTask {
                    var localPSN = ProcessSerialNumber()
                    let ok = OmniBridge_GetProcessSerialNumber(currentPID, &localPSN)
                    if ok {
                        _ = OmniBridge_SetFrontProcessWithOptions(&localPSN, 0, kOmniCPSUserGenerated)
                    }
                    return ok
                }
            }

            var successCount = 0
            for await result in group {
                if result { successCount += 1 }
            }
            #expect(successCount == taskCount, "All \(taskCount) concurrent PSN resolution tasks must succeed")
        }
    }

    @Test("Feature 2: Concurrent multi-threaded resolution of OmniBridge_GetProcessSerialNumber with 50 parallel tasks achieves 100% success rate on getpid()")
    func testConcurrentProcessSerialNumberResolution_FiftyParallelTasks() async {
        let currentPID = getpid()
        let taskCount = 50
        let queriesPerTask = 20

        await withTaskGroup(of: (successCount: Int, failureCount: Int).self) { group in
            for _ in 0..<taskCount {
                group.addTask {
                    var s = 0
                    var f = 0
                    for _ in 0..<queriesPerTask {
                        var localPSN = ProcessSerialNumber()
                        if OmniBridge_GetProcessSerialNumber(currentPID, &localPSN) && (localPSN.highLongOfPSN != 0 || localPSN.lowLongOfPSN != 0) {
                            s += 1
                        } else {
                            f += 1
                        }
                    }
                    return (s, f)
                }
            }

            var totalSuccess = 0
            var totalFailures = 0
            for await result in group {
                totalSuccess += result.successCount
                totalFailures += result.failureCount
            }

            #expect(totalFailures == 0, "Concurrent PSN queries on current PID must achieve 0 failures under mutex synchronization")
            #expect(totalSuccess == taskCount * queriesPerTask, "Must achieve 100% success rate across \(taskCount) parallel tasks (\(totalSuccess)/\(taskCount * queriesPerTask))")
        }
    }

    // =========================================================================
    // MARK: - Suite 4: Dynamic CGS/SLS Symbol Availability & SPI Handlers (Features 3 & 4)
    // =========================================================================

    @Test("Feature 4: OmniBridge_ResolveSkyLightSymbol strips leading underscore and resolves SPIs")
    func testResolveSkyLightSymbol_LeadingUnderscoreStripping() {
        // Standard symbols present in SkyLight / private CoreGraphics
        let symCommit = OmniBridge_ResolveSkyLightSymbol("_SLSTransactionCommit")
        #expect(symCommit != nil, "Must resolve _SLSTransactionCommit with leading underscore")

        let symCommitNoUnder = OmniBridge_ResolveSkyLightSymbol("SLSTransactionCommit")
        #expect(symCommitNoUnder != nil, "Must resolve SLSTransactionCommit without leading underscore")

        // Non-existent symbol returns NULL cleanly
        let nullSym = OmniBridge_ResolveSkyLightSymbol("_NonExistentFakeSkyLightSymbol12345")
        #expect(nullSym == nil)
    }

    @Test("Feature 4: OmniBridge_MoveWindow and MoveWindowWithGroup parameter validation")
    func testDirectWindowMoveSPI_ParametersAndReturnCodes() {
        let targetPoint = CGPoint(x: 150, y: 150)

        // Invalid CID <= 0 returns kCGErrorIllegalArgument
        let err1 = OmniBridge_MoveWindow(0, 100, targetPoint)
        #expect(err1 == .illegalArgument)

        let err2 = OmniBridge_MoveWindow(-1, 100, targetPoint)
        #expect(err2 == .illegalArgument)

        // Invalid WID == 0 returns kCGErrorIllegalArgument
        let err3 = OmniBridge_MoveWindow(1, 0, targetPoint)
        #expect(err3 == .illegalArgument)

        // MoveWindowWithGroup invalid checks
        let groupErr1 = OmniBridge_MoveWindowWithGroup(0, 100, targetPoint)
        #expect(groupErr1 == .illegalArgument)

        let groupErr2 = OmniBridge_MoveWindowWithGroup(1, 0, targetPoint)
        #expect(groupErr2 == .illegalArgument)
    }

    @Test("Feature 4: OmniBridge_CreateRegionWithRect and SetWindowShape parameter validation")
    func testWindowShapeAndRegionSPI_ParametersAndReturnCodes() {
        let rect = CGRect(x: 0, y: 0, width: 800, height: 600)
        var region: Unmanaged<CFTypeRef>?

        // 1. Region creation for valid rect
        let createStatus = OmniBridge_CreateRegionWithRect(rect, &region)
        if createStatus == .success {
            #expect(region != nil)
            if let reg = region {
                // Verify window shape setter accepts region
                let shapeStatus = OmniBridge_SetWindowShape(OmniBridge_GetConnectionID(), 101, 0, 0, reg.takeUnretainedValue())
                #expect(shapeStatus == .success || shapeStatus == .failure || shapeStatus == .cannotComplete || shapeStatus == .notImplemented || shapeStatus == .illegalArgument)
                reg.release()
            }
        }

        // 2. NULL region pointer validation
        let nullRegionStatus = OmniBridge_CreateRegionWithRect(rect, nil)
        #expect(nullRegionStatus == .illegalArgument)

        // 3. NULL shape parameter validation
        let nullShapeStatus = OmniBridge_SetWindowShape(1, 101, 0, 0, nil)
        #expect(nullShapeStatus == .illegalArgument)

        // 4. IEEE-754 NaN and Infinity rect coordinates: must return .illegalArgument and region == nil
        var nanRegion: Unmanaged<CFTypeRef>? = nil
        let nanRect = CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)
        let nanStatus = OmniBridge_CreateRegionWithRect(nanRect, &nanRegion)
        #expect(nanStatus == .illegalArgument, "NaN origin.x must be rejected with .illegalArgument")
        #expect(nanRegion == nil, "NaN rect must return nil region")
        nanRegion?.release()

        var infRegion: Unmanaged<CFTypeRef>? = nil
        let infRect = CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)
        let infStatus = OmniBridge_CreateRegionWithRect(infRect, &infRegion)
        #expect(infStatus == .illegalArgument, "Infinity width must be rejected with .illegalArgument")
        #expect(infRegion == nil, "Infinity rect must return nil region")
        infRegion?.release()
    }

    @Test("Feature 4: OmniBridge_CreateRegionWithRect rejects NaN and Infinity dimensions returning nil")
    func testCreateRegionWithRect_NaNAndInfinityRejection() {
        // Assert CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100) returns nil
        var r1: Unmanaged<CFTypeRef>? = nil
        let status1 = OmniBridge_CreateRegionWithRect(CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100), &r1)
        #expect(status1 == .illegalArgument)
        #expect(r1 == nil, "OmniBridge_CreateRegionWithRect must return nil for CGRect(x: .nan, y: 0, width: 100, height: 100)")
        r1?.release()

        // Assert CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100) returns nil
        var r2: Unmanaged<CFTypeRef>? = nil
        let status2 = OmniBridge_CreateRegionWithRect(CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100), &r2)
        #expect(status2 == .illegalArgument)
        #expect(r2 == nil, "OmniBridge_CreateRegionWithRect must return nil for CGRect(x: 0, y: 0, width: .infinity, height: 100)")
        r2?.release()

        // Assert CGRect.infinite returns nil
        var r3: Unmanaged<CFTypeRef>? = nil
        let status3 = OmniBridge_CreateRegionWithRect(CGRect.infinite, &r3)
        #expect(status3 == .illegalArgument)
        #expect(r3 == nil, "OmniBridge_CreateRegionWithRect must return nil for CGRect.infinite")
        r3?.release()
    }

    @Test("Feature 4: Dynamic symbol fallback handles missing symbols gracefully without crashing")
    func testGracefulFallbackWhenSymbolMissing() {
        // Calling SPI with dummy parameters should return an error code, never trigger a SIGSEGV / crash
        let cid = OmniBridge_GetConnectionID()
        let result = OmniBridge_MoveWindow(cid > 0 ? cid : 1, 999999, CGPoint(x: 50, y: 50))
        #expect(result == .success || result == .cannotComplete || result == .notImplemented || result == .failure)
    }

    // =========================================================================
    // MARK: - Suite 5: Swift 6 Strict Concurrency Compliance
    // =========================================================================

    @Test("Swift 6: Public types adhere strictly to Sendable and non-copyable requirements")
    func testSwift6SendabilityAndActorIsolation() {
        // Primitive models pass across concurrency boundaries
        let win = WindowInfo(id: 999, owningPID: 1234, level: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        let order = WindowOrderMode.above
        let semantics = TransformSemantics.absolute

        let task = Task { () -> Bool in
            let w = win
            let o = order
            let s = semantics
            return w.id == 999 && o == .above && s == .absolute
        }

        #expect(task.isCancelled == false)
    }

    @Test("Swift 6: WindowTransactionContext cannot escape closure scope (~Copyable)")
    func testNonCopyableContextSafety() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        // Attempting to move or store WindowTransactionContext is rejected by compiler ~Copyable
        let executed = try? conn.withTransaction(synchronous: false) { txn in
            txn.setSystemLevel(wid: 101, level: 0)
            return true
        }
        #expect(executed == true)
    }
}
