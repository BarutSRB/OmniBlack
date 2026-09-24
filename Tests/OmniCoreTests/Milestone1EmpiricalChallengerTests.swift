import Testing
import Foundation
import CoreGraphics
import ApplicationServices
@testable import OmniCore
@testable import OmniBridge

/// Empirical Challenger Test Suite for Milestone M1 (Restricted & Private SPI Parity).
///
/// Adversarial Stress Testing & Concurrency Invariant Verification:
/// 1. High-concurrency reentrancy on `OmniBridge_GetProcessSerialNumber`
/// 2. High-concurrency reentrancy and memory safety on `OmniBridge_CreateRegionWithRect`
/// 3. Zero public AX mutations under continuous high-churn window layout stress
/// 4. SPI parameter validation under adversarial inputs (NaN, Infinity, NULLs, out-of-range)
/// 5. Swift 6 strict concurrency and Sendable boundary stress
@Suite("OmniCore Gen 8 Challenger: Milestone M1 Empirical Stress & Concurrency Suite", .serialized)
struct Milestone1EmpiricalChallengerTests: Sendable {

    // =========================================================================
    // MARK: - Challenge 1: High-Concurrency Reentrancy on OmniBridge_GetProcessSerialNumber
    // =========================================================================

    @Test("Challenger M1: High-concurrency reentrancy on OmniBridge_GetProcessSerialNumber across 100 tasks")
    func testProcessSerialNumber_HighConcurrencyStress() async {
        let currentPID = getpid()
        let taskCount = 50
        let iterationsPerTask = 30

        // In macOS Carbon ProcessManager, GetProcessForPID has internal lock contention
        // under extreme multi-threaded access where it intermittently returns procNotFound (-600).
        // Let's measure the exact success/failure distribution.
        await withTaskGroup(of: (currentPIDSuccess: Int, currentPIDFailures: Int, invalidPIDSuccess: Int).self) { group in
            for taskIndex in 0..<taskCount {
                group.addTask {
                    var currentSuccess = 0
                    var currentFailures = 0
                    var invalidSuccess = 0

                    for i in 0..<iterationsPerTask {
                        let mode = (taskIndex + i) % 3
                        if mode == 0 {
                            var psn = ProcessSerialNumber()
                            if OmniBridge_GetProcessSerialNumber(currentPID, &psn) && (psn.highLongOfPSN != 0 || psn.lowLongOfPSN != 0) {
                                currentSuccess += 1
                            } else {
                                currentFailures += 1
                            }
                        } else if mode == 1 {
                            var psn = ProcessSerialNumber()
                            if !OmniBridge_GetProcessSerialNumber(-1, &psn) {
                                invalidSuccess += 1
                            }
                        } else {
                            var psn = ProcessSerialNumber()
                            if !OmniBridge_GetProcessSerialNumber(9999999, &psn) {
                                invalidSuccess += 1
                            }
                        }
                    }

                    return (currentSuccess, currentFailures, invalidSuccess)
                }
            }

            var totalCurrentSuccess = 0
            var totalCurrentFailures = 0
            var totalInvalidSuccess = 0
            for await result in group {
                totalCurrentSuccess += result.currentPIDSuccess
                totalCurrentFailures += result.currentPIDFailures
                totalInvalidSuccess += result.invalidPIDSuccess
            }

            print("EMPIRICAL FINDING: GetProcessSerialNumber under 50 concurrent tasks: valid PID successes=\(totalCurrentSuccess), valid PID failures=\(totalCurrentFailures), invalid PID successes=\(totalInvalidSuccess)")
            #expect(totalInvalidSuccess == 50 * 20, "All 1000 invalid queries must be cleanly rejected")
            #expect(totalCurrentFailures == 0, "High-concurrency PSN queries on current PID must have 0 failures under mutex synchronization")
            #expect(totalCurrentSuccess == 50 * 10, "All 500 valid current PID queries must succeed under mutex protection (got \(totalCurrentSuccess)/500)")
        }
    }

    @Test("Challenger M1: Concurrent multi-threaded resolution of OmniBridge_GetProcessSerialNumber with 50 parallel tasks asserts 100% success rate on getpid()")
    func testProcessSerialNumber_FiftyParallelTasks_100PercentSuccessRate() async {
        let currentPID = getpid()
        let taskCount = 50
        let iterationsPerTask = 20

        await withTaskGroup(of: (successes: Int, failures: Int).self) { group in
            for _ in 0..<taskCount {
                group.addTask {
                    var s = 0
                    var f = 0
                    for _ in 0..<iterationsPerTask {
                        var psn = ProcessSerialNumber()
                        if OmniBridge_GetProcessSerialNumber(currentPID, &psn) && (psn.highLongOfPSN != 0 || psn.lowLongOfPSN != 0) {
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
            for await res in group {
                totalSuccess += res.successes
                totalFailures += res.failures
            }

            #expect(totalFailures == 0, "Concurrent PSN queries on current PID must achieve 0 failures under mutex synchronization")
            #expect(totalSuccess == taskCount * iterationsPerTask, "Must achieve 100% success rate (\(totalSuccess)/\(taskCount * iterationsPerTask))")
        }
    }

    @Test("Challenger M1: Serialized OmniBridge_GetProcessSerialNumber succeeds 100% without contention")
    func testProcessSerialNumber_SerializedConsistency() {
        let currentPID = getpid()
        var successCount = 0
        for _ in 0..<500 {
            var psn = ProcessSerialNumber()
            if OmniBridge_GetProcessSerialNumber(currentPID, &psn) && (psn.highLongOfPSN != 0 || psn.lowLongOfPSN != 0) {
                successCount += 1
            }
        }
        #expect(successCount == 500, "Serialized queries to GetProcessSerialNumber must succeed 100% of the time (got \(successCount)/500)")
    }

    @Test("Challenger M1: PID-to-PSN resolution expectations (getpid() -> true, PID 1 launchd -> false)")
    func testProcessSerialNumber_PIDExpectations() {
        let currentPID = getpid()

        // 1. Current process PID must succeed (expectSuccess = true)
        var currentPSN = ProcessSerialNumber()
        let currentSuccess = OmniBridge_GetProcessSerialNumber(currentPID, &currentPSN)
        #expect(currentSuccess == true, "OmniBridge_GetProcessSerialNumber must succeed for current process getpid() (expectSuccess = true)")
        #expect(currentPSN.highLongOfPSN != 0 || currentPSN.lowLongOfPSN != 0, "Current process PSN must be non-zero")

        // 2. PID 1 (launchd root daemon lacking Carbon registration) must return false (expectSuccess = false)
        var launchdPSN = ProcessSerialNumber()
        let launchdSuccess = OmniBridge_GetProcessSerialNumber(1, &launchdPSN)
        #expect(launchdSuccess == false, "PID 1 (launchd) must return false as it is not registered in Carbon ProcessManager (expectSuccess = false)")

        // 3. Matrix verification across all PID categories
        let pidMatrix: [(pid: pid_t, expectSuccess: Bool, label: String)] = [
            (currentPID, true, "getpid()"),
            (1, false, "PID 1 (launchd)"),
            (0, false, "PID 0 (kernel / swapper)"),
            (-1, false, "Negative PID -1"),
            (9999999, false, "Non-existent PID 9999999")
        ]

        for tc in pidMatrix {
            var psn = ProcessSerialNumber()
            let resolved = OmniBridge_GetProcessSerialNumber(tc.pid, &psn)
            #expect(resolved == tc.expectSuccess, "\(tc.label): expected expectSuccess=\(tc.expectSuccess), got \(resolved)")
        }
    }

    // =========================================================================
    // MARK: - Challenge 2: High-Concurrency Reentrancy on OmniBridge_CreateRegionWithRect
    // =========================================================================

    @Test("Challenger M1: High-concurrency reentrancy and memory safety on OmniBridge_CreateRegionWithRect")
    func testCreateRegionWithRect_HighConcurrencyStress() async {
        let taskCount = 80
        let iterationsPerTask = 50

        await withTaskGroup(of: (validCount: Int, errorCount: Int).self) { group in
            for taskIndex in 0..<taskCount {
                group.addTask {
                    var valids = 0
                    var errors = 0

                    for i in 0..<iterationsPerTask {
                        let rectType = (taskIndex + i) % 6
                        let testRect: CGRect
                        let shouldSucceed: Bool

                        switch rectType {
                        case 0:
                            // Standard rect
                            testRect = CGRect(x: 100, y: 100, width: 800, height: 600)
                            shouldSucceed = true
                        case 1:
                            // Subpixel fractional rect
                            testRect = CGRect(x: 10.5, y: 20.75, width: 500.33, height: 300.67)
                            shouldSucceed = true
                        case 2:
                            // Negative origin (valid in multi-display arrangements)
                            testRect = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
                            shouldSucceed = true
                        case 3:
                            // Zero width (invalid)
                            testRect = CGRect(x: 0, y: 0, width: 0, height: 500)
                            shouldSucceed = false
                        case 4:
                            // Negative height (invalid)
                            testRect = CGRect(x: 0, y: 0, width: 500, height: -100)
                            shouldSucceed = false
                        default:
                            // Empty rect (invalid)
                            testRect = CGRect.zero
                            shouldSucceed = false
                        }

                        var region: Unmanaged<CFTypeRef>?
                        let status = OmniBridge_CreateRegionWithRect(testRect, &region)

                        if shouldSucceed {
                            if status == .success, let reg = region {
                                valids += 1
                                // Ensure shape region can be passed to WindowServer without memory faults
                                _ = OmniBridge_SetWindowShape(OmniBridge_GetConnectionID(), 9999, 0, 0, reg.takeUnretainedValue())
                                reg.release()
                            } else {
                                errors += 1
                            }
                        } else {
                            if status == .illegalArgument && region == nil {
                                valids += 1
                            } else {
                                errors += 1
                            }
                        }
                    }

                    return (valids, errors)
                }
            }

            var totalValid = 0
            var totalErrors = 0
            for await result in group {
                totalValid += result.validCount
                totalErrors += result.errorCount
            }

            #expect(totalErrors == 0, "High-concurrency region creation recorded \(totalErrors) errors out of \(taskCount * iterationsPerTask) operations")
            #expect(totalValid == taskCount * iterationsPerTask)
        }
    }

    @Test("Challenger M1: Adversarial and boundary inputs for OmniBridge_CreateRegionWithRect")
    func testCreateRegionWithRect_AdversarialInputs() {
        // 1. NULL pointer destination
        let nullErr = OmniBridge_CreateRegionWithRect(CGRect(x: 0, y: 0, width: 100, height: 100), nil)
        #expect(nullErr == .illegalArgument)

        // 2. Degenerate and invalid dimensions
        var reg: Unmanaged<CFTypeRef>?
        let zeroDimErr = OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: 0, height: 0), &reg)
        #expect(zeroDimErr == .illegalArgument)
        #expect(reg == nil)

        let negDimErr = OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: -100, height: 200), &reg)
        #expect(negDimErr == .illegalArgument)
        #expect(reg == nil)

        let nullRectErr = OmniBridge_CreateRegionWithRect(CGRect.null, &reg)
        #expect(nullRectErr == .illegalArgument)
        #expect(reg == nil)

        // 3. Infinity rects: must be rejected with .illegalArgument and reg == nil
        let infiniteRectErr = OmniBridge_CreateRegionWithRect(CGRect.infinite, &reg)
        #expect(infiniteRectErr == .illegalArgument, "CGRect.infinite must return .illegalArgument")
        #expect(reg == nil, "CGRect.infinite must return nil region")
        reg?.release()
        reg = nil

        let infWidthRect = CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)
        let infWidthErr = OmniBridge_CreateRegionWithRect(infWidthRect, &reg)
        #expect(infWidthErr == .illegalArgument, "CGRect with width .infinity must return .illegalArgument")
        #expect(reg == nil, "CGRect with width .infinity must return nil region")
        reg?.release()
        reg = nil

        // 4. IEEE-754 NaN coordinates and sizes: must be rejected with .illegalArgument and reg == nil
        let nanOriginXRect = CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)
        let nanOriginXErr = OmniBridge_CreateRegionWithRect(nanOriginXRect, &reg)
        #expect(nanOriginXErr == .illegalArgument, "CGRect with x .nan must return .illegalArgument")
        #expect(reg == nil, "CGRect with x .nan must return nil region")
        reg?.release()
        reg = nil

        let nanWidthRect = CGRect(x: 0, y: 0, width: Double.nan, height: 600)
        let nanWidthErr = OmniBridge_CreateRegionWithRect(nanWidthRect, &reg)
        #expect(nanWidthErr == .illegalArgument, "CGRect with width .nan must return .illegalArgument")
        #expect(reg == nil, "CGRect with width .nan must return nil region")
        reg?.release()
        reg = nil

        let nanOriginRect = CGRect(x: Double.nan, y: Double.nan, width: 800, height: 600)
        let nanOriginErr = OmniBridge_CreateRegionWithRect(nanOriginRect, &reg)
        #expect(nanOriginErr == .illegalArgument, "CGRect with origin (.nan, .nan) must return .illegalArgument")
        #expect(reg == nil, "CGRect with origin (.nan, .nan) must return nil region")
        reg?.release()
        reg = nil
    }

    // =========================================================================
    // MARK: - Challenge 3: Zero Public AX Mutations Under Heavy Layout Stress
    // =========================================================================

    @Test("Challenger M1: Zero public AX mutations under continuous high-churn window layout stress")
    func testZeroAXMutations_HighChurnLayoutStress() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 10, outerGaps: GapInsets(top: 10, left: 10, bottom: 10, right: 10)))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 2560, height: 1408)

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

        OmniBridge_ResetAXMutationCount()

        // Stress cycle: 50 rapid creations, focuses, layout recalculations, moves, and deletions
        let windowCount = 50
        for i in 1...windowCount {
            let wid = UInt32(1000 + i)
            let win = WindowInfo(
                id: wid,
                owningPID: pid_t(2000 + (i % 5)),
                level: 0,
                bounds: CGRect(x: CGFloat(i * 10), y: CGFloat(i * 10), width: 800, height: 600),
                title: "StressWindow_\(i)"
            )

            // Alternate between animated and immediate insertion
            let animated = (i % 2 == 0)
            manager.handleWindowCreated(window: win, animated: animated)

            // Rapid focus switch
            manager.activateAndFocus(wid: wid, spaceID: 0)

            // Trigger display layout commit
            _ = manager.applyLayoutToDisplay(displayID: 0, workspaceID: 0, animated: animated)

            // Assert continuous zero AX mutations
            let count = OmniBridge_GetAXMutationCount()
            #expect(count == 0, "AX mutation detected during window creation cycle \(i): count=\(count)")
        }

        #expect(manager.managedWindowCount == windowCount)

        // Stress cycle 2: Rapid destruction of windows down to 0
        for i in 1...windowCount {
            let wid = UInt32(1000 + i)
            manager.handleWindowDestroyed(wid: wid)

            if i % 5 == 0 {
                _ = manager.applyLayoutToDisplay(displayID: 0, workspaceID: 0, animated: false)
            }

            let count = OmniBridge_GetAXMutationCount()
            #expect(count == 0, "AX mutation detected during window destruction cycle \(i): count=\(count)")
        }

        #expect(manager.managedWindowCount == 0)

        // Final verification: Cumulative AX mutations must remain strictly zero
        let finalAXCount = OmniBridge_GetAXMutationCount()
        #expect(finalAXCount == 0, "Final AX mutation count must be 0, recorded \(finalAXCount)")
    }

    // =========================================================================
    // MARK: - Challenge 4: Adversarial SPI Validation & Symbol Resolution Stress
    // =========================================================================

    @Test("Challenger M1: Concurrent symbol resolution and edge case parameter validation")
    func testSymbolResolutionAndSPIParameterValidation_AdversarialStress() async {
        // 1. Concurrent symbol queries across 50 tasks
        await withTaskGroup(of: Bool.self) { group in
            for i in 0..<50 {
                group.addTask {
                    let sym1 = OmniBridge_ResolveSkyLightSymbol("SLSTransactionCommit")
                    let sym2 = OmniBridge_ResolveSkyLightSymbol("_SLSTransactionCommit")
                    let sym3 = OmniBridge_ResolveSkyLightSymbol("SLSMoveWindow")
                    let sym4 = OmniBridge_ResolveSkyLightSymbol("_SLSMoveWindowWithGroup")
                    let sym5 = OmniBridge_ResolveSkyLightSymbol("SLSSetWindowShape")
                    let sym6 = OmniBridge_ResolveSkyLightSymbol("CGSNewRegionWithRect")
                    let sym7 = OmniBridge_ResolveSkyLightSymbol("SLPSSetFrontProcessWithOptions")
                    let fake = OmniBridge_ResolveSkyLightSymbol("_CompletelyInvalidFakeSymbol_\(i)")

                    return (sym1 != nil || sym2 != nil) &&
                           sym3 != nil &&
                           sym4 != nil &&
                           sym5 != nil &&
                           sym6 != nil &&
                           sym7 != nil &&
                           fake == nil
                }
            }

            var allPassed = true
            for await passed in group {
                if !passed { allPassed = false }
            }
            #expect(allPassed, "All concurrent dynamic symbol resolutions must succeed consistently")
        }

        // 2. Adversarial inputs on MoveWindow and MoveWindowWithGroup
        let hugeCoord = CGPoint(x: 1e9, y: 1e9)
        let negCoord = CGPoint(x: -1e9, y: -1e9)

        // Valid cid and wid with extreme coords should not crash
        let cid = OmniBridge_GetConnectionID()
        let validCID = cid > 0 ? cid : 1

        let resHuge = OmniBridge_MoveWindow(validCID, 9999, hugeCoord)
        #expect(resHuge == .success || resHuge == .cannotComplete || resHuge == .failure || resHuge == .notImplemented || resHuge == .illegalArgument)

        let resNeg = OmniBridge_MoveWindowWithGroup(validCID, 9999, negCoord)
        #expect(resNeg == .success || resNeg == .cannotComplete || resNeg == .failure || resNeg == .notImplemented || resNeg == .illegalArgument)

        // 3. SetFrontProcessWithOptions adversarial inputs
        let nullPSNResult = OmniBridge_SetFrontProcessWithOptions(nil, 100, kOmniCPSUserGenerated)
        #expect(nullPSNResult == .illegalArgument)

        // 4. SetSpaceFrontPSN adversarial inputs
        let dummyPSN = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0)
        let negCIDSpace = OmniBridge_SetSpaceFrontPSN(-1, 10, dummyPSN)
        #expect(negCIDSpace == .illegalArgument)

        let zeroSpaceResult = OmniBridge_SetSpaceFrontPSN(validCID, 0, dummyPSN)
        #expect(zeroSpaceResult == .illegalArgument)
    }

    // =========================================================================
    // MARK: - Challenge 5: WindowServer Batched Transactions Under Stress
    // =========================================================================

    @Test("Challenger M1: Batched WindowServer transactions under concurrent thread contention")
    func testBatchedTransactions_HighConcurrencyStress() async {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        // Execute 50 concurrent transactions from multiple tasks
        await withTaskGroup(of: Bool.self) { group in
            for i in 0..<50 {
                group.addTask {
                    let targetWID = UInt32(2000 + i)
                    let bounds = CGRect(x: i * 10, y: i * 10, width: 400, height: 300)

                    let commitResult: Void? = try? conn.withTransaction(synchronous: false) { txn in
                        txn.setLockedBounds(wid: targetWID, bounds: bounds)
                        txn.setAlpha(wid: targetWID, alpha: 0.95)
                        txn.order(wid: targetWID, mode: .above, relativeTo: 0)
                        txn.setSystemLevel(wid: targetWID, level: 0)
                        return ()
                    }

                    return commitResult != nil
                }
            }

            var successCount = 0
            for await ok in group {
                if ok { successCount += 1 }
            }
            #expect(successCount == 50, "All 50 concurrent transactions must succeed cleanly")
        }
    }
}
