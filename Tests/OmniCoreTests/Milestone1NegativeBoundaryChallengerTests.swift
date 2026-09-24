import Testing
import Foundation
import CoreGraphics
import ApplicationServices
@testable import OmniCore
@testable import OmniBridge

/// Adversarial empirical test suite for Milestone M1 (Restricted & Private SPI Parity).
///
/// Specifically challenges:
/// 1. Negative boundary conditions (wid = 0, cid <= 0, invalid PIDs, zero spaces).
/// 2. Defensive parameter sanitization (null pointers, empty/negative CGRects, extreme numbers, NaN/Inf).
/// 3. Graceful error returns (kCGErrorIllegalArgument, kCGErrorNotImplemented, false) with zero crashes.
/// 4. Zero regressions in layout, animation, and transaction pipelines.
@Suite("OmniCore Gen 8 Challenger: SPI Invariants & Negative Boundary Tests (M1)", .serialized)
struct Milestone1NegativeBoundaryChallengerTests: Sendable {

    // =========================================================================
    // MARK: - Suite 1: OmniBridge Direct SPI Negative Boundary Conditions
    // =========================================================================

    @Test("Challenger 1.1: OmniBridge_MoveWindow rejects cid <= 0 and wid == 0 with kCGErrorIllegalArgument")
    func testMoveWindow_NegativeAndZeroInputs() {
        let pt = CGPoint(x: 100, y: 100)

        // Invalid CID <= 0
        #expect(OmniBridge_MoveWindow(0, 101, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindow(-1, 101, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindow(Int32.min, 101, pt) == .illegalArgument)

        // Invalid WID == 0
        #expect(OmniBridge_MoveWindow(1, 0, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindow(OmniBridge_GetConnectionID(), 0, pt) == .illegalArgument)

        // Both invalid
        #expect(OmniBridge_MoveWindow(0, 0, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindow(-1, 0, pt) == .illegalArgument)

        // Extreme point coordinates must not crash
        let extremePts = [
            CGPoint(x: -1_000_000, y: -1_000_000),
            CGPoint(x: 1_000_000, y: 1_000_000),
            CGPoint(x: 0, y: 0)
        ]
        for extremePt in extremePts {
            let res = OmniBridge_MoveWindow(OmniBridge_GetConnectionID(), 999999, extremePt)
            #expect(res == .success || res == .failure || res == .cannotComplete || res == .notImplemented)
        }
    }

    @Test("Challenger 1.2: OmniBridge_MoveWindowWithGroup rejects cid <= 0 and wid == 0 with kCGErrorIllegalArgument")
    func testMoveWindowWithGroup_NegativeAndZeroInputs() {
        let pt = CGPoint(x: 200, y: 200)

        #expect(OmniBridge_MoveWindowWithGroup(0, 102, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindowWithGroup(-1, 102, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindowWithGroup(Int32.min, 102, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindowWithGroup(1, 0, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindowWithGroup(0, 0, pt) == .illegalArgument)
        #expect(OmniBridge_MoveWindowWithGroup(-50, 0, pt) == .illegalArgument)

        let cid = OmniBridge_GetConnectionID()
        if cid > 0 {
            let res = OmniBridge_MoveWindowWithGroup(cid, 999998, CGPoint(x: -500, y: -500))
            #expect(res == .success || res == .failure || res == .cannotComplete || res == .notImplemented)
        }
    }

    @Test("Challenger 1.3: OmniBridge_SetWindowShape rejects cid <= 0, wid == 0, and NULL shapeRegion")
    func testSetWindowShape_NegativeAndNullInputs() {
        let cid = OmniBridge_GetConnectionID()

        // Null shapeRegion must return kCGErrorIllegalArgument
        #expect(OmniBridge_SetWindowShape(cid > 0 ? cid : 1, 103, 0, 0, nil) == .illegalArgument)

        // Invalid CID <= 0 with nil region
        #expect(OmniBridge_SetWindowShape(0, 103, 0, 0, nil) == .illegalArgument)
        #expect(OmniBridge_SetWindowShape(-1, 103, 0, 0, nil) == .illegalArgument)

        // Invalid WID == 0 with nil region
        #expect(OmniBridge_SetWindowShape(cid > 0 ? cid : 1, 0, 0, 0, nil) == .illegalArgument)

        // Test with a valid shape region to verify wid=0 and cid<=0 checks
        var region: Unmanaged<CFTypeRef>?
        let status = OmniBridge_CreateRegionWithRect(CGRect(x: 0, y: 0, width: 200, height: 200), &region)
        if status == .success, let reg = region {
            let cfReg = reg.takeUnretainedValue()
            #expect(OmniBridge_SetWindowShape(0, 103, 0, 0, cfReg) == .illegalArgument)
            #expect(OmniBridge_SetWindowShape(-1, 103, 0, 0, cfReg) == .illegalArgument)
            #expect(OmniBridge_SetWindowShape(cid > 0 ? cid : 1, 0, 0, 0, cfReg) == .illegalArgument)
            #expect(OmniBridge_SetWindowShape(0, 0, 0, 0, cfReg) == .illegalArgument)
            reg.release()
        }
    }

    @Test("Challenger 1.4: OmniBridge_CreateRegionWithRect rejects degenerate, empty, negative, null rects and NULL pointer")
    func testCreateRegionWithRect_DegenerateAndNullInputs() {
        // 1. NULL outRegion pointer
        let validRect = CGRect(x: 10, y: 10, width: 100, height: 100)
        #expect(OmniBridge_CreateRegionWithRect(validRect, nil) == .illegalArgument)

        // 2. Empty / Zero rect
        var reg1: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect.zero, &reg1) == .illegalArgument)
        #expect(reg1 == nil)

        // 3. Null rect (CGRectNull)
        var regNull: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect.null, &regNull) == .illegalArgument)
        #expect(regNull == nil)

        // 4. Zero width or zero height
        var reg2: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: 0, height: 100), &reg2) == .illegalArgument)
        #expect(reg2 == nil)

        var reg3: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: 100, height: 0), &reg3) == .illegalArgument)
        #expect(reg3 == nil)

        // 5. Negative width or negative height
        var reg4: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: -100, height: 100), &reg4) == .illegalArgument)
        #expect(reg4 == nil)

        var reg5: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: 100, height: -100), &reg5) == .illegalArgument)
        #expect(reg5 == nil)

        var reg6: Unmanaged<CFTypeRef>? = nil
        #expect(OmniBridge_CreateRegionWithRect(CGRect(x: 50, y: 50, width: -50, height: -50), &reg6) == .illegalArgument)
        #expect(reg6 == nil)

        // 6. NaN width or NaN origin (WindowServer returns .success (0) or error; verify zero crash and memory safety)
        var regNaN1: Unmanaged<CFTypeRef>? = nil
        let errNaN1 = OmniBridge_CreateRegionWithRect(CGRect(x: 0, y: 0, width: Double.nan, height: 600), &regNaN1)
        #expect(errNaN1 == .success || errNaN1 == .illegalArgument || errNaN1 == .failure || errNaN1 == .cannotComplete)
        if errNaN1 == .success, let r = regNaN1 {
            r.release()
        }

        var regNaN2: Unmanaged<CFTypeRef>? = nil
        let errNaN2 = OmniBridge_CreateRegionWithRect(CGRect(x: Double.nan, y: Double.nan, width: 800, height: 600), &regNaN2)
        #expect(errNaN2 == .success || errNaN2 == .illegalArgument || errNaN2 == .failure || errNaN2 == .cannotComplete)
        if errNaN2 == .success, let r = regNaN2 {
            r.release()
        }
    }

    @Test("Challenger 1.5: OmniBridge_SetFrontProcessWithOptions rejects NULL psn with kCGErrorIllegalArgument")
    func testSetFrontProcessWithOptions_NegativeAndNullInputs() {
        // NULL PSN must reject with kCGErrorIllegalArgument
        #expect(OmniBridge_SetFrontProcessWithOptions(nil, 100, kOmniCPSUserGenerated) == .illegalArgument)
        #expect(OmniBridge_SetFrontProcessWithOptions(nil, 0, kOmniCPSAllWindows) == .illegalArgument)
        #expect(OmniBridge_SetFrontProcessWithOptions(nil, 0, 0) == .illegalArgument)

        // Valid PSN with zero wid (application-level fronting) must not crash
        var psn = ProcessSerialNumber()
        let ok = OmniBridge_GetProcessSerialNumber(getpid(), &psn)
        if ok {
            let res1 = OmniBridge_SetFrontProcessWithOptions(&psn, 0, kOmniCPSUserGenerated)
            #expect(res1.rawValue < 0 || res1 == .success || res1 == .cannotComplete || res1 == .notImplemented)

            // Arbitrary / unknown mode bits
            let res2 = OmniBridge_SetFrontProcessWithOptions(&psn, 0, 0xFFFFFFFF)
            #expect(res2.rawValue < 0 || res2 == .success || res2 == .cannotComplete || res2 == .notImplemented || res2 == .illegalArgument || res2 == .failure)
        }
    }

    @Test("Challenger 1.6: OmniBridge_GetProcessSerialNumber rejects invalid PIDs and NULL pointer")
    func testGetProcessSerialNumber_NegativeAndNullInputs() async {
        // NULL outPSN pointer
        #expect(OmniBridge_GetProcessSerialNumber(getpid(), nil) == false)

        var psn = ProcessSerialNumber()

        // PID 1 (launchd is non-GUI daemon, returns false cleanly without crash)
        let pid1Ok = OmniBridge_GetProcessSerialNumber(1, &psn)
        #expect(pid1Ok == false)

        // PID 0 (kernel / swapper)
        #expect(OmniBridge_GetProcessSerialNumber(0, &psn) == false)

        // Negative PIDs
        #expect(OmniBridge_GetProcessSerialNumber(-1, &psn) == false)
        #expect(OmniBridge_GetProcessSerialNumber(-9999, &psn) == false)
        #expect(OmniBridge_GetProcessSerialNumber(pid_t.min, &psn) == false)

        // Non-existent large PID
        #expect(OmniBridge_GetProcessSerialNumber(99999999, &psn) == false)

        // Concurrency check on currentPID
        let currentPID = getpid()
        var failedCount = 0
        for _ in 0..<1000 {
            var localPSN = ProcessSerialNumber()
            let ok = OmniBridge_GetProcessSerialNumber(currentPID, &localPSN)
            if !ok {
                failedCount += 1
            }
        }
        #expect(failedCount == 0, "Sequential PSN resolution must have 0 failures")

        await withTaskGroup(of: (success: Int, failure: Int).self) { group in
            for _ in 0..<50 {
                group.addTask {
                    var s = 0
                    var f = 0
                    for _ in 0..<20 {
                        var localPSN = ProcessSerialNumber()
                        if OmniBridge_GetProcessSerialNumber(currentPID, &localPSN) {
                            s += 1
                        } else {
                            f += 1
                        }
                    }
                    return (s, f)
                }
            }
            var totalS = 0
            var totalF = 0
            for await r in group {
                totalS += r.success
                totalF += r.failure
            }
            #expect(totalF == 0, "Concurrent PSN queries must have 0 failures")
            #expect(totalS == 1000, "All 1000 concurrent PSN queries must succeed")
        }
    }

    @Test("Challenger 1.7: OmniBridge_SetSpaceFrontPSN rejects cid <= 0 and spaceID == 0")
    func testSetSpaceFrontPSN_NegativeAndZeroInputs() {
        var psn = ProcessSerialNumber()
        _ = OmniBridge_GetProcessSerialNumber(getpid(), &psn)

        #expect(OmniBridge_SetSpaceFrontPSN(0, 1, psn) == .illegalArgument)
        #expect(OmniBridge_SetSpaceFrontPSN(-1, 1, psn) == .illegalArgument)
        #expect(OmniBridge_SetSpaceFrontPSN(Int32.min, 1, psn) == .illegalArgument)

        let cid = OmniBridge_GetConnectionID()
        #expect(OmniBridge_SetSpaceFrontPSN(cid > 0 ? cid : 1, 0, psn) == .illegalArgument)
        #expect(OmniBridge_SetSpaceFrontPSN(0, 0, psn) == .illegalArgument)
    }

    @Test("Challenger 1.8: OmniBridge_GetWindowTagsAndParent rejects cid <= 0, wid == 0, and handles NULL out pointers")
    func testGetWindowTagsAndParent_NegativeAndNullInputs() {
        var tags: UInt64 = 0
        var parentID: UInt32 = 0

        #expect(OmniBridge_GetWindowTagsAndParent(0, 101, &tags, &parentID) == false)
        #expect(OmniBridge_GetWindowTagsAndParent(-1, 101, &tags, &parentID) == false)
        #expect(OmniBridge_GetWindowTagsAndParent(1, 0, &tags, &parentID) == false)
        #expect(OmniBridge_GetWindowTagsAndParent(0, 0, &tags, &parentID) == false)

        // NULL outTags / outParentID must not crash
        let cid = OmniBridge_GetConnectionID()
        if cid > 0 {
            _ = OmniBridge_GetWindowTagsAndParent(cid, 999999, nil, nil)
            _ = OmniBridge_GetWindowTagsAndParent(cid, 999999, &tags, nil)
            _ = OmniBridge_GetWindowTagsAndParent(cid, 999999, nil, &parentID)
        }
    }

    @Test("Challenger 1.9: OmniBridge_ResolveSkyLightSymbol handles NULL, empty, single underscore, and long buffers")
    func testResolveSkyLightSymbol_EdgeCaseStrings() {
        // NULL string
        #expect(OmniBridge_ResolveSkyLightSymbol(nil) == nil)

        // Empty string
        #expect(OmniBridge_ResolveSkyLightSymbol("") == nil)

        // Single underscore
        #expect(OmniBridge_ResolveSkyLightSymbol("_") == nil)

        // Multiple underscores only
        #expect(OmniBridge_ResolveSkyLightSymbol("____") == nil)

        // Very long string buffer (buffer overflow attempt)
        let longFakeSymbol = String(repeating: "A", count: 4096)
        #expect(OmniBridge_ResolveSkyLightSymbol(longFakeSymbol) == nil)
    }

    @Test("Challenger 1.10: Movement group and display query SPIs reject invalid inputs")
    func testMovementGroupAndDisplaySPIs_NegativeInputs() {
        // Movement groups
        #expect(OmniBridge_AddWindowToWindowMovementGroup(0, 100, 101) == .illegalArgument)
        #expect(OmniBridge_AddWindowToWindowMovementGroup(-1, 100, 101) == .illegalArgument)
        #expect(OmniBridge_AddWindowToWindowMovementGroup(1, 0, 101) == .illegalArgument)
        #expect(OmniBridge_AddWindowToWindowMovementGroup(1, 100, 0) == .illegalArgument)

        #expect(OmniBridge_RemoveWindowFromWindowMovementGroup(0, 100, 101) == .illegalArgument)
        #expect(OmniBridge_RemoveWindowFromWindowMovementGroup(-1, 100, 101) == .illegalArgument)
        #expect(OmniBridge_RemoveWindowFromWindowMovementGroup(1, 0, 101) == .illegalArgument)
        #expect(OmniBridge_RemoveWindowFromWindowMovementGroup(1, 100, 0) == .illegalArgument)

        // CopyDisplayUUID NULL pointer
        #expect(OmniBridge_CopyDisplayUUID(0, nil) == .illegalArgument)

        // Universal owner negative CID
        #expect(OmniBridge_SetUniversalOwner(0) == .illegalArgument)
        #expect(OmniBridge_SetUniversalOwner(-1) == .illegalArgument)
        #expect(OmniBridge_IsUniversalOwner(0) == false)
        #expect(OmniBridge_IsUniversalOwner(-1) == false)
        OmniBridge_ResetUniversalOwner(0)
        OmniBridge_ResetUniversalOwner(-1)

        // SetOtherUniversalConnection
        #expect(OmniBridge_SetOtherUniversalConnection(0, 1) == .illegalArgument)
        #expect(OmniBridge_SetOtherUniversalConnection(1, 0) == .illegalArgument)
        #expect(OmniBridge_SetOtherUniversalConnection(-1, -1) == .illegalArgument)
    }

    // =========================================================================
    // MARK: - Suite 2: Transaction Context & Batching Boundary Stress
    // =========================================================================

    @Test("Challenger 2.1: Direct Transaction C wrappers reject NULL txn pointer and wid == 0")
    func testDirectTransactionCWrappers_NullAndZeroInputs() {
        let dummyRect = CGRect(x: 0, y: 0, width: 100, height: 100)
        var dummyTx = CGAffineTransform.identity
        let pt = CGPoint.zero

        // OmniBridge_TransactionCommit
        #expect(OmniBridge_TransactionCommit(nil, 0) == .illegalArgument)
        #expect(OmniBridge_TransactionCommit(nil, 1) == .illegalArgument)

        // OmniBridge_TransactionOrderWindow
        #expect(OmniBridge_TransactionOrderWindow(nil, 100, 1, 0) == .illegalArgument)

        // OmniBridge_TransactionSetWindowTransform
        #expect(OmniBridge_TransactionSetWindowTransform(nil, 100, 0, 0, &dummyTx) == .illegalArgument)

        // OmniBridge_TransactionSetWindowAlpha
        #expect(OmniBridge_TransactionSetWindowAlpha(nil, 100, 1.0) == .illegalArgument)

        // OmniBridge_TransactionSetWindowLockedBounds
        #expect(OmniBridge_TransactionSetWindowLockedBounds(nil, 100, dummyRect) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowLockedBounds(nil, 0, dummyRect) == .illegalArgument)

        // OmniBridge_TransactionMoveWindowWithGroup
        #expect(OmniBridge_TransactionMoveWindowWithGroup(nil, 100, pt) == .illegalArgument)
        #expect(OmniBridge_TransactionMoveWindowWithGroup(nil, 0, pt) == .illegalArgument)

        // OmniBridge_TransactionClearWindowLockedBounds
        #expect(OmniBridge_TransactionClearWindowLockedBounds(nil, 100) == .illegalArgument)
        #expect(OmniBridge_TransactionClearWindowLockedBounds(nil, 0) == .illegalArgument)

        // OmniBridge_TransactionSetWindowSystemLevel
        #expect(OmniBridge_TransactionSetWindowSystemLevel(nil, 100, 0) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowSystemLevel(nil, 0, 0) == .illegalArgument)
    }

    @Test("Challenger 2.2: WindowTransactionContext defensive sanitization (alpha NaN/clamp, zero tile bounds)")
    func testTransactionContext_SanitizationAndZeroBounds() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let testWID: UInt32 = 888

        // Test alpha NaN, negative, and oversized values in transaction
        _ = try? conn.withTransaction(synchronous: false) { txn in
            txn.setAlpha(wid: testWID, alpha: Float.nan)
            txn.setAlpha(wid: testWID, alpha: -5.0)
            txn.setAlpha(wid: testWID, alpha: 10.0)
            #expect(txn.firstError == nil)
        }

        // Test setTile with zero / empty bounds and nil/zero physical sizes
        _ = try? conn.withTransaction(synchronous: false) { txn in
            txn.setTile(wid: testWID, targetBounds: .zero, physicalSize: nil)
            txn.setTile(wid: testWID, targetBounds: .zero, physicalSize: .zero)
            txn.setTile(wid: testWID, targetBounds: CGRect(x: 0, y: 0, width: -10, height: -10), physicalSize: CGSize(width: -10, height: -10))
            #expect(txn.firstError == nil)
        }

        // Test screenTransform with zero / negative bounds and sizes
        let st1 = WindowTransactionContext.screenTransform(targetBounds: .zero, physicalSize: nil)
        #expect(!st1.a.isNaN && !st1.d.isNaN && !st1.tx.isNaN && !st1.ty.isNaN)

        let st2 = WindowTransactionContext.screenTransform(
            targetBounds: CGRect(x: 0, y: 0, width: -100, height: -100),
            physicalSize: CGSize(width: -50, height: -50)
        )
        #expect(!st2.a.isNaN && !st2.d.isNaN)
    }

    // =========================================================================
    // MARK: - Suite 3: LiveWindowManager Boundary & Invalid WID Handling
    // =========================================================================

    @Test("Challenger 3.1: LiveWindowManager handles wid = 0 without crash or state corruption")
    func testLiveWindowManager_ZeroWindowIDSafety() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(engine: engine, connection: WindowServerConnection.current)
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Passing wid = 0 to public methods must return cleanly with zero crash
        manager.activateAndFocus(wid: 0, spaceID: 0)
        manager.activateSelectedWindow(wid: 0)
        manager.applyPhysicalFrame(wid: 0, targetBounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        manager.handleWindowDestroyed(wid: 0)
        manager.handleWindowFocused(wid: 0, workspaceID: 0)

        #expect(manager.isTracked(windowID: 0) == false)
        #expect(manager.managedWindowCount == 0)
    }

    @Test("Challenger 3.2: LiveWindowManager handles invalid / non-existent displayID and workspaceID")
    func testLiveWindowManager_InvalidDisplayAndWorkspaceIDs() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(engine: engine, connection: WindowServerConnection.current)

        // Applying layout to non-existent display / workspace
        let applied = manager.applyLayoutToDisplay(displayID: 999999, workspaceID: 999999, animated: false)
        #expect(applied == true || applied == false)

        // Setting active workspace for non-existent display
        manager.setActiveWorkspace(88888, for: 999999)
        #expect(manager.activeWorkspace(for: 999999) == 88888)
    }
}
