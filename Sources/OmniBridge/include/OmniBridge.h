#ifndef OMNI_BRIDGE_H
#define OMNI_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <mach/message.h>
#include <mach/ndr.h>
#include <servers/bootstrap.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <ApplicationServices/ApplicationServices.h>
#include "OmniWMLayerCorners.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ========================================================================= */
/* Mach Service Names                                                       */
/* ========================================================================= */

#define DOCK_SERVICE_NAME               "com.apple.dock.server"
#define DOCK_SPACES_SERVICE_NAME        "com.apple.dock.spaces"
#define DOCK_FULLSCREEN_SERVICE_NAME    "com.apple.dock.fullscreen"
#define DOCK_NOTIFICATION_SERVICE_NAME  "com.apple.dock.notificationcenter"
#define WINDOWSERVER_SERVICE_NAME       "com.apple.windowserver.active"

/* ========================================================================= */
/* Mach MIG Subsystem 96500 Constants & Message IDs (96500 to 96551)        */
/* ========================================================================= */

#define DOCK_MIG_BASE_MSG_ID                        96500
#define DOCK_MIG_MAX_MSG_ID                         96551
#define DOCK_MIG_ROUTINE_COUNT                      52
#define DOCK_MIG_MAX_MESSAGE_SIZE                   4096

#define DOCK_MSG_SET_ITEM_TITLE                     96500
#define DOCK_MSG_BOUNCE_APP_TILE                    96501
#define DOCK_MSG_UNUSED_96502                       96502
#define DOCK_MSG_UNUSED_96503                       96503
#define DOCK_MSG_SET_DRAG_STATUS                    96504
#define DOCK_MSG_COPY_PREFERENCES                   96505
#define DOCK_MSG_SET_PREFERENCES                    96506
#define DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE         96507
#define DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE   96508
#define DOCK_MSG_RESTORE_WINDOW_WITH_ORDER          96509
#define DOCK_MSG_UNUSED_96510                       96510
#define DOCK_MSG_REMOVE_WINDOW                      96511
#define DOCK_MSG_UPDATE_WINDOW                      96512
#define DOCK_MSG_UNUSED_96513                       96513
#define DOCK_MSG_UNUSED_96514                       96514
#define DOCK_MSG_RESTORE_ITEM_ASYNC                 96515
#define DOCK_MSG_GET_SPECIAL_PORT                   96516
#define DOCK_MSG_REVEAL_WINDOW_FOR_SHOW_DESKTOP     96517
#define DOCK_MSG_GET_CONTAINER_RECT                 96518
#define DOCK_MSG_GET_RECT_AND_ORIENTATION           96519
#define DOCK_MSG_GET_BOOLEAN_PREFERENCE             96520
#define DOCK_MSG_SET_BOOLEAN_PREFERENCE             96521
#define DOCK_MSG_GET_FLOAT_PREFERENCE               96522
#define DOCK_MSG_SET_FLOAT_PREFERENCE               96523
#define DOCK_MSG_GET_ENUM_PREFERENCE                96524
#define DOCK_MSG_SET_ENUM_PREFERENCE                96525
#define DOCK_MSG_GET_ORIENTATION_PREFERENCE         96526
#define DOCK_MSG_SET_ORIENTATION_PREFERENCE         96527
#define DOCK_MSG_GET_WORKSPACES_KEY_BINDINGS        96528
#define DOCK_MSG_SET_WORKSPACES_KEY_BINDINGS        96529
#define DOCK_MSG_GET_WORKSPACES_APP_BINDINGS        96530
#define DOCK_MSG_SET_WORKSPACES_APP_BINDINGS        96531
#define DOCK_MSG_UNUSED_96532                       96532
#define DOCK_MSG_GET_WORKSPACES_COUNT_PREFERENCE    96533
#define DOCK_MSG_UNUSED_96534                       96534
#define DOCK_MSG_UNUSED_96535                       96535
#define DOCK_MSG_UNUSED_96536                       96536
#define DOCK_MSG_UNUSED_96537                       96537
#define DOCK_MSG_SEND_DRAG_WINDOW_MESSAGE           96538
#define DOCK_MSG_SET_PROCESS_BITMAP                 96539
#define DOCK_MSG_REMOVE_PROCESS_BITMAP              96540
#define DOCK_MSG_SET_MINIMIZED_WINDOW_BITMAP        96541
#define DOCK_MSG_REMOVE_MINIMIZED_WINDOW_BITMAP     96542
#define DOCK_MSG_SET_TRASH_WINDOW_BITMAP            96543
#define DOCK_MSG_SEND_NOTIFICATION                  96544
#define DOCK_MSG_ADD_FILE_TO_DOCK                   96545
#define DOCK_MSG_DSX_SET_MINI_VIEW                  96546
#define DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE  96547
#define DOCK_MSG_SET_DESKTOP_FOR_DISPLAY_AND_SPACE  96548
#define DOCK_MSG_SET_PROCESS_LABEL                  96549
#define DOCK_MSG_SET_WINDOW_LABEL                   96550
#define DOCK_MSG_SET_PROCESS_RECENTS                96551

/* Window Ordering Constants */
#define kDockBridgeOrderAbove   ((int32_t)1)
#define kDockBridgeOrderBelow   ((int32_t)-1)
#define kDockBridgeOrderOut     ((int32_t)0)
#define kDockBridgeOrderIn      ((int32_t)1)

static inline mach_msg_bits_t OmniBridge_MachMsghBits(mach_msg_type_name_t remote, mach_msg_type_name_t local) {
    return MACH_MSGH_BITS(remote, local);
}

/* Generic Mach Message Structure for Dock IPC */
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t header;
    uint32_t body_type;
    uint32_t command_id;
    uint32_t payload_length;
    uint8_t payload[128];
} OmniMachMessage;

/* Standard MIG error/status reply */
typedef struct {
    mach_msg_header_t head;
    NDR_record_t      ndr;
    kern_return_t     retCode;
} OmniMIGSimpleReply;

/* Specific reply for 96519 GetRectAndOrientation */
typedef struct {
    mach_msg_header_t head;
    NDR_record_t      ndr;
    CGRect            rect;
    int32_t           orientation;
    int32_t           pinning;
    kern_return_t     retCode;
} OmniMIGGetRectReply;
#pragma pack(pop)

/* Compatibility Typedefs */
typedef OmniMachMessage DockMachMessage;

/* ========================================================================= */
/* Mach MIG Dummy Responder Server API                                       */
/* ========================================================================= */

/**
 * Checks in com.apple.dock.server (or custom serviceName) with bootstrap server
 * and spawns a background responder thread that absorbs all 52 MIG routines,
 * returning valid empty/standard responses to prevent AppKit/system crashes.
 *
 * @param serviceName Name of bootstrap service to check in (default: DOCK_SERVICE_NAME).
 * @param outServerPort Output receive port.
 * @return 0 on success, or Mach error code.
 */
int OmniBridge_StartDockMachServer(const char *serviceName, mach_port_t *outServerPort);

/**
 * Stops the background Mach dummy responder server and cleans up receive ports.
 */
void OmniBridge_StopDockMachServer(void);

/**
 * Demultiplexer function that processes an incoming Mach message for the Dock subsystem.
 */
boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t *reply);

/* ========================================================================= */
/* SkyLight Wrapper Declarations                                             */
/* ========================================================================= */

int32_t OmniBridge_GetConnectionID(void);
bool OmniBridge_IsSkyLightLoaded(void);
uint64_t OmniBridge_GetActiveSpace(int32_t cid);
CFArrayRef OmniBridge_CopyManagedDisplaySpaces(int32_t cid);
CFArrayRef OmniBridge_CopySpacesForWindows(int32_t cid, int32_t selector, CFArrayRef windowList);
CGError OmniBridge_GetWindowBounds(int32_t cid, uint32_t wid, CGRect *outBounds);
CGError OmniBridge_GetWindowOwner(int32_t cid, uint32_t wid, int32_t *outPID);
CGError OmniBridge_GetWindowLevel(int32_t cid, uint32_t wid, int32_t *outLevel);
CFArrayRef OmniBridge_CopyWindowsWithOptionsAndTags(int32_t cid, uint32_t owner, CFArrayRef spaces, uint32_t options, uint32_t *setTags, uint32_t *clearTags);

void* OmniBridge_TransactionCreate(int32_t cid);
CGError OmniBridge_TransactionCommit(void *txn, int32_t synchronous);
CGError OmniBridge_TransactionOrderWindow(void *txn, uint32_t wid, int32_t order, uint32_t relWid);
CGError OmniBridge_TransactionSetWindowTransform(void *txn, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform);
CGError OmniBridge_TransactionSetWindowAlpha(void *txn, uint32_t wid, float alpha);
void OmniBridge_TransactionMoveWindowsToSpace(void *txn, CFArrayRef windowList, uint64_t spaceID);
CGError OmniBridge_TransactionSetWindowLockedBounds(void *txn, uint32_t wid, CGRect bounds);
CGError OmniBridge_CopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID);

CGError OmniBridge_SetUniversalOwner(int32_t cid);
CGError OmniBridge_SetOtherUniversalConnection(int32_t cid, int32_t otherCID);
bool OmniBridge_IsUniversalOwner(int32_t cid);
void OmniBridge_ResetUniversalOwner(int32_t cid);

CGError OmniBridge_TransactionSetWindowSystemLevel(void *txn, uint32_t wid, int32_t level);
CGError OmniBridge_AddWindowToWindowMovementGroup(int32_t cid, uint32_t parentWID, uint32_t childWID);
CGError OmniBridge_RemoveWindowFromWindowMovementGroup(int32_t cid, uint32_t parentWID, uint32_t childWID);
CGImageRef OmniBridge_CaptureWindowContents(int32_t cid, uint32_t wid, CGRect rect, uint32_t options);
CGError OmniBridge_GetConnectionPID(int32_t cid, pid_t *outPID);

kern_return_t OmniBridge_LookUpMachPort(const char *serviceName, mach_port_t *outPort);
kern_return_t OmniBridge_SendMachMessage(mach_port_t port, mach_msg_header_t *msg, mach_msg_size_t size);
kern_return_t OmniBridge_SendDockRPC(
    mach_port_t serverPort,
    mach_port_t replyPort,
    mach_msg_id_t msgId,
    mach_msg_header_t *outReply,
    mach_msg_size_t replyBufferSize,
    uint32_t timeoutMs
);
kern_return_t OmniBridge_ProbeMachService(const char *serviceName, mach_port_t *outPort);
kern_return_t OmniBridge_RecoverMachPort(const char *serviceName, mach_port_t port);
mach_port_t OmniBridge_AllocateReceivePort(void);
kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port);
kern_return_t OmniBridge_RequestDeadNameNotification(mach_port_t targetPort, mach_port_t notifyPort, mach_port_t *outPrevious);
kern_return_t OmniBridge_ReceiveDeadNameNotification(mach_port_t notifyPort, uint32_t timeoutMs, mach_port_t *outDeadPort);

bool OmniBridge_GetWindowPID(int32_t cid, uint32_t wid, pid_t *outPID);
bool OmniBridge_IsProcessTrusted(void);
AXUIElementRef OmniBridge_CopyWindowAXElement(pid_t pid, uint32_t wid);
bool OmniBridge_SetWindowPosition(AXUIElementRef windowElement, CGPoint pos);
bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size);
bool OmniBridge_RaiseWindow(AXUIElementRef windowElement);
bool OmniBridge_FocusWindow(AXUIElementRef windowElement);

/* ========================================================================= */
/* System Gestures & DisplayLink / VBlank Synchronization                    */
/* ========================================================================= */

CGError OmniBridge_RegisterForSystemGestures(int32_t cid, uint32_t wid, uint32_t gestureMask);

typedef void (*OmniDisplayLinkCallback)(void *userData, double nowSeconds, double targetSeconds);

void* OmniBridge_CreateDisplayLink(OmniDisplayLinkCallback callback, void *userData);
bool OmniBridge_StartDisplayLink(void *displayLinkRef);
bool OmniBridge_StopDisplayLink(void *displayLinkRef);
void OmniBridge_DestroyDisplayLink(void *displayLinkRef);

/* ========================================================================= */
/* DockBridge Backward Compatibility Aliases                                 */
/* ========================================================================= */

#define DockBridge_GetConnectionID                OmniBridge_GetConnectionID
#define DockBridge_IsSkyLightLoaded               OmniBridge_IsSkyLightLoaded
#define DockBridge_GetActiveSpace                 OmniBridge_GetActiveSpace
#define DockBridge_CopyManagedDisplaySpaces       OmniBridge_CopyManagedDisplaySpaces
#define DockBridge_CopySpacesForWindows           OmniBridge_CopySpacesForWindows
#define DockBridge_GetWindowBounds                OmniBridge_GetWindowBounds
#define DockBridge_GetWindowOwner                 OmniBridge_GetWindowOwner
#define DockBridge_GetWindowLevel                 OmniBridge_GetWindowLevel
#define DockBridge_CopyWindowsWithOptionsAndTags  OmniBridge_CopyWindowsWithOptionsAndTags
#define DockBridge_TransactionCreate              OmniBridge_TransactionCreate
#define DockBridge_TransactionCommit              OmniBridge_TransactionCommit
#define DockBridge_TransactionOrderWindow         OmniBridge_TransactionOrderWindow
#define DockBridge_TransactionSetWindowTransform  OmniBridge_TransactionSetWindowTransform
#define DockBridge_TransactionSetWindowAlpha      OmniBridge_TransactionSetWindowAlpha
#define DockBridge_TransactionMoveWindowsToSpace  OmniBridge_TransactionMoveWindowsToSpace
#define DockBridge_TransactionSetWindowLockedBounds OmniBridge_TransactionSetWindowLockedBounds
#define DockBridge_CopyDisplayUUID                OmniBridge_CopyDisplayUUID
#define DockBridge_SetUniversalOwner              OmniBridge_SetUniversalOwner
#define DockBridge_SetOtherUniversalConnection    OmniBridge_SetOtherUniversalConnection
#define DockBridge_IsUniversalOwner               OmniBridge_IsUniversalOwner
#define DockBridge_ResetUniversalOwner            OmniBridge_ResetUniversalOwner
#define DockBridge_TransactionSetWindowSystemLevel OmniBridge_TransactionSetWindowSystemLevel
#define DockBridge_AddWindowToWindowMovementGroup OmniBridge_AddWindowToWindowMovementGroup
#define DockBridge_RemoveWindowFromWindowMovementGroup OmniBridge_RemoveWindowFromWindowMovementGroup
#define DockBridge_CaptureWindowContents          OmniBridge_CaptureWindowContents
#define DockBridge_GetConnectionPID               OmniBridge_GetConnectionPID
#define DockBridge_LookUpMachPort                 OmniBridge_LookUpMachPort
#define DockBridge_SendMachMessage                OmniBridge_SendMachMessage
#define DockBridge_AllocateReceivePort            OmniBridge_AllocateReceivePort
#define DockBridge_DeallocateReceivePort          OmniBridge_DeallocateReceivePort
#define DockBridge_RequestDeadNameNotification    OmniBridge_RequestDeadNameNotification
#define DockBridge_ReceiveDeadNameNotification    OmniBridge_ReceiveDeadNameNotification
#define DockBridge_GetWindowPID                   OmniBridge_GetWindowPID
#define DockBridge_IsProcessTrusted               OmniBridge_IsProcessTrusted
#define DockBridge_CopyWindowAXElement            OmniBridge_CopyWindowAXElement
#define DockBridge_SetWindowPosition              OmniBridge_SetWindowPosition
#define DockBridge_SetWindowSize                  OmniBridge_SetWindowSize
#define DockBridge_RaiseWindow                    OmniBridge_RaiseWindow
#define DockBridge_FocusWindow                    OmniBridge_FocusWindow

#ifdef __cplusplus
}
#endif

#endif /* OMNI_BRIDGE_H */
