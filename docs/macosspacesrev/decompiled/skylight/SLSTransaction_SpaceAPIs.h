//
// SLSTransaction_SpaceAPIs.h
// Reverse Engineered SkyLight Private Transaction Space APIs
// Framework: /System/Library/PrivateFrameworks/SkyLight.framework (macOS 27.2 arm64e)
// Subsystem: WindowServer Atomic State Transaction Engine (SLSTransaction)
//

#ifndef SLSTransaction_SpaceAPIs_h
#define SLSTransaction_SpaceAPIs_h

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: - Types

typedef int32_t CGSConnectionID;
typedef CFTypeRef SLSTransactionRef;

// MARK: - Transaction Byte Stream Opcodes
// Verified directly from ARM64 disassembly of SkyLight.framework (__TEXT,__text)
// Serialization helper: __SLSTransactionEncode_resize, __SLSTransactionEncode_packed64
typedef enum {
    SLSTransactionOpcodeSetSpaceTransform            = 0x1C, // 28: Encodes spaceID, type, 48-byte matrix
    SLSTransactionOpcodeSetSpaceShape                = 0x1D, // 29: Encodes spaceID, shape region
    SLSTransactionOpcodeSetSpaceOrderingWeight       = 0x1E, // 30: Encodes spaceID, weight float
    SLSTransactionOpcodeSetSpaceAbsoluteLevel        = 0x1F, // 31: Encodes spaceID, level int
    SLSTransactionOpcodeSetSpaceAlpha                = 0x20, // 32: Encodes spaceID, alpha float
    SLSTransactionOpcodeWillSwitchSpaces             = 0x23, // 35: Encodes space array count and IDs
    SLSTransactionOpcodeSetManagedDisplayCurrentSpace = 0x2A, // 42: Encodes displayUUID string, spaceID
    SLSTransactionOpcodeSetManagedDisplayIsAnimating = 0x2B, // 43: Encodes displayUUID string, bool
    SLSTransactionOpcodeSetSpaceReveal               = 0x2C  // 44: Encodes spaceID, reveal options
} SLSTransactionSpaceOpcode;

// MARK: - Transaction Lifecycle APIs

/*!
 * @function SLSTransactionCreate
 * @abstract Allocates and initializes an atomic state transaction batch stream.
 * @param cid Active WindowServer connection handle (CGSMainConnectionID()).
 * @result A retained SLSTransactionRef object.
 */
CFTypeRef SLSTransactionCreate(CGSConnectionID cid);

/*!
 * @function SLSTransactionCommit
 * @abstract Flushes the byte stream to WindowServer via mach_msg and applies updates atomically.
 * @param transaction The target SLSTransactionRef.
 * @param flags Commit synchronization flags (0 for standard synchronous commit).
 */
void SLSTransactionCommit(CFTypeRef transaction, uint32_t flags);

/*!
 * @function SLSTransactionCommitUsingMethod
 * @abstract Commits transaction using a specific delivery method (e.g. async, fenced, or immediate).
 * @param transaction The target SLSTransactionRef.
 * @param method Delivery method index (0=standard, 1=async, 2=with fence).
 */
void SLSTransactionCommitUsingMethod(CFTypeRef transaction, uint32_t method);

// MARK: - Space Transformation APIs

/*!
 * @function SLSTransactionSetSpaceTransform
 * @abstract Applies a 2D affine transformation matrix to all windows associated with a space.
 * @discussion
 *   Disassembly Address: 0x18719A3E4
 *   Opcode: 0x1C
 *   Wire Format:
 *     [0x00] uint8_t  opcode = 0x1C
 *     [0x01] uint8_t  packed64_spaceID[1..9 bytes] (via __SLSTransactionEncode_packed64)
 *     [var]  uint32_t transformType (0 = standard affine 2D, 1 = 3D perspective)
 *     [var]  double   matrix[6] (48 bytes: a, b, c, d, tx, ty)
 * @param transaction Target SLSTransactionRef.
 * @param spaceID 64-bit CGS space identifier.
 * @param transformType 0 for 2D CGAffineTransform.
 * @param transform Pointer to 3x3 2D affine transformation matrix.
 */
void SLSTransactionSetSpaceTransform(
    CFTypeRef transaction,
    uint64_t spaceID,
    uint32_t transformType,
    const CGAffineTransform *transform
);

/*!
 * @function SLSTransactionSetSpaceAlpha
 * @abstract Sets the global opacity of all visual content within the specified space.
 * @discussion
 *   Disassembly Address: 0x18719AB00 (virtual export 0x000ABB00)
 *   Opcode: 0x20
 *   Wire Format:
 *     [0x00] uint8_t opcode = 0x20
 *     [0x01] packed64_spaceID
 *     [var]  float   alpha (IEEE-754 32-bit single precision)
 * @param transaction Target SLSTransactionRef.
 * @param spaceID 64-bit CGS space identifier.
 * @param alpha Opacity value between 0.0 (fully transparent) and 1.0 (fully opaque).
 */
void SLSTransactionSetSpaceAlpha(
    CFTypeRef transaction,
    uint64_t spaceID,
    float alpha
);

// MARK: - Display Binding & Space Switching APIs

/*!
 * @function SLSTransactionSetManagedDisplayCurrentSpace
 * @abstract Atomically binds a managed display to a target active workspace.
 * @discussion
 *   Disassembly Address: 0x18719BFB0 (virtual export 0x000ACFB0)
 *   Opcode: 0x2A
 *   Wire Format:
 *     [0x00] uint8_t opcode = 0x2A
 *     [0x01] UUIDString (via __ZL32_SLSTransactionEncode_UUIDString)
 *     [var]  packed64_spaceID
 * @param transaction Target SLSTransactionRef.
 * @param displayUUID CFStringRef containing display UUID.
 * @param spaceID 64-bit space identifier to make active on the display.
 */
void SLSTransactionSetManagedDisplayCurrentSpace(
    CFTypeRef transaction,
    CFStringRef displayUUID,
    uint64_t spaceID
);

/*!
 * @function SLSTransactionSetManagedDisplayIsAnimating
 * @abstract Notifies WindowServer that a display is undergoing an active space animation or gesture.
 * @discussion
 *   Disassembly Address: 0x18719C070 (virtual export 0x000AD070)
 *   Opcode: 0x2B
 *   Wire Format:
 *     [0x00] uint8_t opcode = 0x2B
 *     [0x01] UUIDString
 *     [var]  uint8_t isAnimating (0 or 1)
 * @param transaction Target SLSTransactionRef.
 * @param displayUUID CFStringRef containing display UUID.
 * @param isAnimating Boolean flag indicating animation state.
 */
void SLSTransactionSetManagedDisplayIsAnimating(
    CFTypeRef transaction,
    CFStringRef displayUUID,
    Boolean isAnimating
);

/*!
 * @function SLSTransactionWillSwitchSpaces
 * @abstract Informs WindowServer of an imminent space switch, preparing window caches.
 * @discussion
 *   Disassembly Address: 0x18719B1C4 (virtual export 0x000AC1C4)
 *   Opcode: 0x23
 *   Wire Format:
 *     [0x00] uint8_t  opcode = 0x23
 *     [0x01] uint32_t spaceCount
 *     [0x05] packed64 spaceIDs[spaceCount]
 * @param transaction Target SLSTransactionRef.
 * @param spaceList CFArrayRef containing NSNumber/UInt64 space identifiers.
 */
void SLSTransactionWillSwitchSpaces(
    CFTypeRef transaction,
    CFArrayRef spaceList
);

#ifdef __cplusplus
}
#endif

#endif /* SLSTransaction_SpaceAPIs_h */
