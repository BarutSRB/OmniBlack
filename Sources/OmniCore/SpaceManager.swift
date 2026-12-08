import Foundation
import CoreGraphics
import CoreFoundation
import OmniBridge

/// High-level, memory-safe manager for macOS WindowServer Spaces.
public struct SpaceManager: Sendable {
    public let connection: WindowServerConnection

    public init(connection: WindowServerConnection = WindowServerConnection()) {
        self.connection = connection
    }

    /// Returns the active space ID for the current connection, or 0 if inactive.
    public func getActiveSpaceID() -> UInt64 {
        guard connection.isActive else { return 0 }
        return OmniBridge_GetActiveSpace(connection.connectionID)
    }

    /// Queries WindowServer for all managed display spaces and parses them safely.
    public func getDisplaySpaces() throws -> [DisplayInfo] {
        guard connection.isActive else {
            throw OmniError.invalidConnection
        }

        guard let unmanagedSpaces = OmniBridge_CopyManagedDisplaySpaces(connection.connectionID) else {
            throw OmniError.querySpacesFailed
        }

        let cfSpaces = unmanagedSpaces.takeRetainedValue()
        guard let displayDicts = cfSpaces as? [[String: Any]] else {
            throw OmniError.parseSpacesFailed("Top-level spaces CFArray could not be cast to [[String: Any]]")
        }

        var displays = try Self.parseDisplaySpaces(displayDicts)
        Self.enrichWithLiveDisplays(&displays)
        return displays
    }

    /// Pure, testable parser that converts raw display-space dictionaries into typed DisplayInfo.
    public static func parseDisplaySpaces(_ displayDicts: [[String: Any]]) throws -> [DisplayInfo] {
        var displays: [DisplayInfo] = []
        displays.reserveCapacity(displayDicts.count)

        for dispDict in displayDicts {
            guard let displayIDRaw = dispDict["Display Identifier"] else {
                continue
            }
            let displayIdentifier: String
            if let str = displayIDRaw as? String {
                displayIdentifier = str
            } else if let desc = displayIDRaw as? CustomStringConvertible {
                displayIdentifier = desc.description
            } else {
                displayIdentifier = String(describing: displayIDRaw)
            }

            var currentSpaceID: UInt64 = 0
            if let currentDict = dispDict["Current Space"] as? [String: Any] {
                currentSpaceID = extractSpaceID(from: currentDict["id64"]) ?? 0
            }

            var spacesList: [SpaceInfo] = []
            if let rawSpaces = dispDict["Spaces"] as? [[String: Any]] {
                spacesList.reserveCapacity(rawSpaces.count)
                for sDict in rawSpaces {
                    guard let sid = extractSpaceID(from: sDict["id64"]) else {
                        continue
                    }
                    let managedSpaceID = (sDict["ManagedSpaceID"] as? NSNumber)?.intValue
                                         ?? (sDict["ManagedSpaceID"] as? Int) ?? 0
                    let rawType = (sDict["type"] as? NSNumber)?.intValue
                                  ?? (sDict["type"] as? Int) ?? 0
                    let spaceType = SpaceType(rawValue: rawType)
                    let uuid = sDict["uuid"] as? String

                    let spaceInfo = SpaceInfo(
                        id: sid,
                        type: spaceType,
                        displayUUID: displayIdentifier,
                        isCurrent: (sid == currentSpaceID),
                        managedSpaceID: managedSpaceID,
                        uuid: (uuid?.isEmpty == false) ? uuid : nil
                    )
                    spacesList.append(spaceInfo)
                }
            }

            let displayID = (dispDict["id"] as? CGDirectDisplayID)
                ?? (dispDict["CGDirectDisplayID"] as? CGDirectDisplayID)
                ?? 0

            var displayBounds: CGRect = .zero
            if let boundsDict = dispDict["bounds"] as? [String: Any] {
                if let cfDict = boundsDict as CFDictionary?, CGRectMakeWithDictionaryRepresentation(cfDict, &displayBounds) {
                    // Parsed successfully via CoreGraphics standard dictionary representation
                } else {
                    let x = (boundsDict["X"] as? NSNumber)?.doubleValue ?? (boundsDict["x"] as? NSNumber)?.doubleValue ?? 0.0
                    let y = (boundsDict["Y"] as? NSNumber)?.doubleValue ?? (boundsDict["y"] as? NSNumber)?.doubleValue ?? 0.0
                    let w = (boundsDict["Width"] as? NSNumber)?.doubleValue ?? (boundsDict["width"] as? NSNumber)?.doubleValue ?? 0.0
                    let h = (boundsDict["Height"] as? NSNumber)?.doubleValue ?? (boundsDict["height"] as? NSNumber)?.doubleValue ?? 0.0
                    displayBounds = CGRect(x: x, y: y, width: w, height: h)
                }
            } else if let rectVal = dispDict["bounds"] as? NSValue {
                displayBounds = rectVal.rectValue
            } else if let rect = dispDict["bounds"] as? CGRect {
                displayBounds = rect
            }

            displays.append(DisplayInfo(
                id: displayID,
                uuidString: displayIdentifier,
                activeSpaceID: currentSpaceID,
                spaces: spacesList,
                bounds: displayBounds
            ))
        }

        return displays
    }

    public static func extractSpaceID(from value: Any?) -> UInt64? {
        guard let value = value else { return nil }
        if let n = value as? NSNumber {
            if n.stringValue.hasPrefix("-") { return nil }
            let cfNum = n as CFNumber
            if CFNumberIsFloatType(cfNum) { return nil }
            return n.uint64Value
        }
        if let u = value as? UInt64 { return u }
        if let i = value as? Int {
            guard i >= 0 else { return nil }
            return UInt64(i)
        }
        return nil
    }

    private static func enrichWithLiveDisplays(_ displays: inout [DisplayInfo]) {
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: 16)
        var displayCount: UInt32 = 0
        guard OmniBridge_GetPrivateDisplayList(16, &activeDisplays, &displayCount) == .success else {
            return
        }

        var liveDisplays: [(id: CGDirectDisplayID, bounds: CGRect)] = []
        for did in activeDisplays.prefix(Int(displayCount)) {
            var bounds = CGRect.zero
            if OmniBridge_GetPrivateDisplayBounds(did, &bounds) == .success,
               bounds.width > 1, bounds.height > 1 {
                liveDisplays.append((did, bounds))
            }
        }
        let mainDisplay = liveDisplays.first(where: { $0.bounds.contains(CGPoint.zero) }) ?? liveDisplays.first

        for i in 0..<displays.count {
            if displays[i].uuid.caseInsensitiveCompare("Main") == .orderedSame {
                guard let mainDisplay else { continue }
                displays[i] = DisplayInfo(
                    id: mainDisplay.id,
                    uuidString: displays[i].uuid,
                    activeSpaceID: displays[i].currentSpaceID,
                    spaces: displays[i].spaces,
                    bounds: mainDisplay.bounds
                )
                continue
            }

            for display in liveDisplays {
                let did = display.id
                var cfUUID: Unmanaged<CFUUID>?
                if OmniBridge_CopyDisplayUUID(did, &cfUUID) == .success, let cfUUID {
                    let uuid = cfUUID.takeRetainedValue()
                    if let uuidStr = CFUUIDCreateString(nil, uuid) as String? {
                        if uuidStr.caseInsensitiveCompare(displays[i].uuid) == .orderedSame {
                            displays[i] = DisplayInfo(
                                id: did,
                                uuidString: displays[i].uuid,
                                activeSpaceID: displays[i].currentSpaceID,
                                spaces: displays[i].spaces,
                                bounds: display.bounds
                            )
                            break
                        }
                    }
                }
            }
        }
    }

    public func moveWindows(_ windowIDs: [UInt32], toSpace spaceID: UInt64) throws {
        guard connection.isActive else {
            throw OmniError.invalidConnection
        }
        guard !windowIDs.isEmpty else { return }

        guard let txn = OmniBridge_TransactionCreate(connection.connectionID) else {
            throw OmniError.transactionCreationFailed
        }

        let nsWindowIDs = windowIDs.map { NSNumber(value: $0) }
        let cfWindowList = nsWindowIDs as CFArray

        OmniBridge_TransactionMoveWindowsToSpace(txn, cfWindowList, spaceID)

        let commitErr = OmniBridge_TransactionCommit(txn, 1)
        Unmanaged<CFTypeRef>.fromOpaque(txn).release()
        guard commitErr == .success else {
            throw OmniError.transactionCommitFailed(error: commitErr)
        }
    }

    public func moveWindow(_ wid: UInt32, toSpace spaceID: UInt64) throws {
        try moveWindows([wid], toSpace: spaceID)
    }
}
