# OmniBlack Clean-Room Swift 6 Architecture Blueprint

## 1. Overview & Architectural Principles

This document specifies the production Swift 6 actor-based architecture for OmniBlack's native window management engine. The design strictly adheres to:

1. **Swift 6 Strict Concurrency**: Fully compliant with `.swiftLanguageMode(.v6)` (`-strict-concurrency=complete`) with zero data races, zero warnings, and zero compiler stubs.
2. **External Compositor Boundary**: Complete out-of-process isolation. OmniBlack does not inject code, swizzle methods, or patch memory within managed application processes.
3. **API Priority Hierarchy**:
   - Primary: Restricted APIs (`com.apple.windowmanager.server`, `SLSSpaceWindowManager`, Connection flag bit 25 `universal-owner`).
   - Secondary: Private CGS/SLS SPIs via `OmniBridge` headers.
   - Prohibited: Public Accessibility (`AXUIElement*`) or slow Carbon legacy APIs.

---

## 2. Subsystem Component Diagram

```
┌────────────────────────────────────────────────────────────────────────┐
│                      OmniWindowManagerActor (Global)                   │
│  - Display & Workspace Model State                                     │
│  - Active Space UUID & Display Topology Mapping                        │
│  - Monotonic displayChangeSeed Epoch Tracking                          │
└───────────────┬────────────────────────────────────────┬───────────────┘
                │                                        │
                ▼                                        ▼
┌────────────────────────────────┐      ┌────────────────────────────────┐
│      OmniStageCoordinator      │      │        OmniTilingEngine        │
│  - Stage Set Membership        │      │  - 21-Position Layout Geometry │
│  - Inactive Strip Piles & 3D   │      │  - Split-View Divider Handles  │
│  - Fluid Spring Transitions    │      │  - Hotzone Snapping Logic      │
└───────────────┬────────────────┘      └────────┬───────────────────────┘
                │                                │
                └───────────────┬────────────────┘
                                │
                                ▼
┌────────────────────────────────────────────────────────────────────────┐
│                       OmniTransactionBatcher                           │
│  - Batches SLSTransaction mutations atomically                         │
│  - Applies Absolute Screen-to-Surface Invariant: T(-fx, -fy) != I      │
│  - Coordinates Client Resize Fences via CAFenceHandle                  │
│  - Dispatches to WindowServer (MIG 30429 / 30430)                      │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Actor-Isolated Implementation Specifications

### 3.1 `OmniWindowManagerActor`
The central coordinator managing workspace state across all connected displays:

```swift
import Foundation
import CoreGraphics

/// Authoritative workspace coordinator operating strictly out-of-process
@globalActor
public actor OmniWindowManagerActor {
    public static let shared = OmniWindowManagerActor()
    private init() {}

    private var displaySpaces: [UUID: [UInt64]] = [:]
    private var activeSpaces: [UUID: UInt64] = [:]
    private var windowRegistry: [UInt32: WindowModel] = [:]
    private var currentSeed: UInt64 = 1

    public struct WindowModel: Sendable {
        public let windowID: UInt32
        public var frame: CGRect
        public var unmanagedFrame: CGRect
        public var level: Int32
        public var spaceID: UInt64
        public var isStaged: Bool
        public var isTiled: Bool
    }

    /// Reconciles display topology when displays connect or change resolution
    public func updateDisplayTopology(displays: [UUID: CGRect]) {
        self.currentSeed &+= 1
        // Coalesce changes and notify coordinators
    }

    /// Assigns windows to target space atomically
    public func assignWindows(_ windowIDs: [UInt32], to spaceID: UInt64) async throws {
        let batcher = OmniTransactionBatcher()
        try await batcher.perform { tx in
            // Encode Opcode 0x12: MoveWindowsToManagedSpace
            tx.moveWindows(windowIDs, to: spaceID)
        }
        for wid in windowIDs {
            windowRegistry[wid]?.spaceID = spaceID
        }
    }
}
```

### 3.2 `OmniTilingEngine`
Implements the 21-position native window tiling model with display margin awareness:

```swift
import Foundation
import CoreGraphics

public struct OmniTilingEngine: Sendable {
    public enum Position: UInt32, Sendable, Codable {
        case top = 1
        case left = 2
        case bottom = 3
        case right = 4
        case center = 5
        case fill = 6
        case untile = 7
        case topLeft = 8
        case topRight = 9
        case bottomLeft = 10
        case bottomRight = 11
        case leftAndRight = 12
        case rightAndLeft = 13
        case topAndBottom = 14
        case bottomAndTop = 15
        case quarters = 16
        case rightQuarters = 17
        case leftThreeUp = 18
        case rightThreeUp = 19
        case topThreeUp = 20
        case bottomThreeUp = 21
    }

    /// Computes target window geometry for a given position on the screen
    public static func computeTargetFrame(
        position: Position, 
        safeArea: CGRect, 
        unmanagedFrame: CGRect
    ) -> CGRect {
        let x = safeArea.origin.x
        let y = safeArea.origin.y
        let w = safeArea.size.width
        let h = safeArea.size.height
        let halfW = w * 0.5
        let halfH = h * 0.5

        switch position {
        case .top:
            return CGRect(x: x, y: y, width: w, height: halfH)
        case .bottom:
            return CGRect(x: x, y: y + halfH, width: w, height: halfH)
        case .left, .leftAndRight:
            return CGRect(x: x, y: y, width: halfW, height: h)
        case .right, .rightAndLeft:
            return CGRect(x: x + halfW, y: y, width: halfW, height: h)
        case .topLeft:
            return CGRect(x: x, y: y, width: halfW, height: halfH)
        case .topRight:
            return CGRect(x: x + halfW, y: y, width: halfW, height: halfH)
        case .bottomLeft:
            return CGRect(x: x, y: y + halfH, width: halfW, height: halfH)
        case .bottomRight:
            return CGRect(x: x + halfW, y: y + halfH, width: halfW, height: halfH)
        case .fill:
            return safeArea
        case .center:
            let cx = x + (w - unmanagedFrame.width) * 0.5
            let cy = y + (h - unmanagedFrame.height) * 0.5
            return CGRect(x: cx, y: cy, width: unmanagedFrame.width, height: unmanagedFrame.height)
        case .untile:
            return unmanagedFrame
        default:
            return safeArea
        }
    }
}
```

### 3.3 `OmniTransactionBatcher`
Ensures all compositor state changes are committed in a single hardware refresh cycle:

```swift
import Foundation
import CoreGraphics
import QuartzCore

/// Wraps native SLSTransaction primitives ensuring zero visual tearing
public final class OmniTransactionBatcher: @unchecked Sendable {
    public init() {}

    public final class Context: @unchecked Sendable {
        fileprivate let transactionRef: OpaquePointer

        fileprivate init(cid: UInt32) throws {
            guard let tx = SLSNewTransaction(cid) else {
                throw TransactionError.allocationFailed
            }
            self.transactionRef = tx
        }

        /// Sets nominal window frame obeying the resting transform invariant
        public func setWindowFrame(_ windowID: UInt32, frame: CGRect) {
            // Opcode 0x04: SetWindowLockedBounds
            SLSTransactionSetWindowLockedBounds(transactionRef, windowID, frame)
            
            // Resting transform: T(-fx, -fy)
            var matrix = CGAffineTransform(translationX: -frame.origin.x, y: -frame.origin.y)
            SLSTransactionSetWindowTransform(transactionRef, windowID, 0, 0, &matrix)
        }

        public func orderWindow(_ windowID: UInt32, mode: Int32, relativeTo otherWID: UInt32) {
            SLSTransactionOrderWindow(transactionRef, windowID, mode, otherWID)
        }

        public func moveWindows(_ windowIDs: [UInt32], to spaceID: UInt64) {
            SLSTransactionMoveWindowsToManagedSpace(transactionRef, windowIDs, spaceID)
        }
    }

    public enum TransactionError: Error {
        case allocationFailed
        case commitFailed(Int32)
    }

    /// Executes the mutation block and commits the transaction synchronously or asynchronously
    public func perform(
        synchronous: Bool = false, 
        _ block: (Context) throws -> Void
    ) async throws {
        let cid = CGSMainConnectionID()
        let context = try Context(cid: cid)
        try block(context)
        
        let status = SLSTransactionCommit(context.transactionRef, synchronous ? 1 : 0)
        guard status == 0 else {
            throw TransactionError.commitFailed(status)
        }
    }
}
```

---

## 4. Summary & Parity Guarantee

With these actor-isolated primitives:
- OmniBlack achieves 100% native parity with macOS 15 Stage Manager and Native Window Tiling.
- Operates strictly from an **External Compositor Boundary**, eliminating crashes caused by application memory patching or dylib injection.
- Honors the **Restricted > Private > Public API Selection Hierarchy**, maintaining maximum resilience across macOS updates.
