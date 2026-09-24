#ifndef OMNI_BRIDGE_MACH_MIG_H
#define OMNI_BRIDGE_MACH_MIG_H

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <mach/message.h>
#include <mach/ndr.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

#include <mach/mig.h>

#pragma pack(push, 4)

/* ========================================================================= */
/* 1. Mach MIG Subsystem Descriptors (64-Bit LP64 / arm64e)                  */
/* ========================================================================= */

typedef struct routine_descriptor_64 {
    mig_impl_routine_t      impl_routine;   /* 8 bytes: Actual server implementation */
    mig_stub_routine_t      stub_routine;   /* 8 bytes: MIG unmarshalling stub       */
    unsigned int            argc;           /* 4 bytes: Word argument count          */
    unsigned int            descr_count;    /* 4 bytes: Out-of-line/port descriptors */
    void                   *arg_descr;      /* 8 bytes: Argument metadata pointer    */
    unsigned int            max_reply_msg;  /* 4 bytes: Maximum reply message size   */
    unsigned int            padding;        /* 4 bytes: Alignment padding            */
} routine_descriptor_64_t;

typedef struct mig_subsystem_64 {
    mig_server_routine_t    server;         /* 8 bytes: Demuxer function pointer     */
    mach_msg_id_t           start;          /* 4 bytes: Minimum message ID           */
    mach_msg_id_t           end;            /* 4 bytes: Maximum message ID + 1       */
    mach_msg_size_t         maxsize;        /* 4 bytes: Maximum reply payload size   */
    vm_address_t            reserved;       /* 8 bytes: Reserved / unused            */
    routine_descriptor_64_t routine[1];     /* Array of 40-byte routine descriptors  */
} mig_subsystem_64_t;

/* ========================================================================= */
/* 2. Subsystem Base Message IDs & Counts (7 Subsystems, 860 Routines)       */
/* ========================================================================= */

#define CGX_RENDEZVOUS_BASE_ID                      29000
#define CGX_RENDEZVOUS_ROUTINE_COUNT                42

#define CGX_SERVICES_BASE_ID                        30000
#define CGX_SERVICES_ROUTINE_COUNT                  648

#define CGX_WINDOWSERVER_BASE_ID                    32000
#define CGX_WINDOWSERVER_ROUTINE_COUNT              74

#define CGX_SERVICES_RELOCATED_BASE_ID              33000
#define CGX_SERVICES_RELOCATED_ROUTINE_COUNT        29

#define CGX_SERVER_RELOCATED_BASE_ID                34000
#define CGX_SERVER_RELOCATED_ROUTINE_COUNT          10

#define CGX_HMD_BASE_ID                             35000
#define CGX_HMD_ROUTINE_COUNT                       5

#define DOCK_SERVER_MIG_BASE_ID                     96500
#define DOCK_SERVER_MIG_ROUTINE_COUNT               52

/* Subsystem 29000: CGXRendezvous Routines */
#define CGX_MSG_GET_SERVER_VERSION                  29000
#define CGX_MSG_CREATE_SESSION                      29001
#define CGX_MSG_CREATE_SESSION_AUDIT                29002
#define CGX_MSG_COPY_SESSION_LIST                   29003
#define CGX_MSG_SESSION_DEATH_WATCH_PORT            29004
#define CGX_MSG_SPIN_CONTROL_NOTIFICATION_PORT      29005
#define CGX_MSG_RELEASE_SESSION                     29006
#define CGX_MSG_SWITCH_CONSOLE_TO_SESSION           29007
#define CGX_MSG_SWITCH_CONSOLE_TO_AUDIT_SESSION     29008
#define CGX_MSG_SESSION_FULL_SCREEN_APP_PID         29009
#define CGX_MSG_GET_SESSION_PORT                    29010
#define CGX_MSG_SET_SESSION_SCREEN_LOCK_WINDOW      29011
#define CGX_MSG_SET_SESSION_SLEEP_WINDOWS           29012
#define CGX_MSG_SET_SESSION_SWITCH_CUBE_ANIMATION   29013
#define CGX_MSG_GET_CONSOLE_DEVICES                 29014
#define CGX_MSG_SET_SESSION_CLIENT_DICTIONARY       29015
#define CGX_MSG_COPY_SESSION_CLIENT_DICTIONARY      29016
#define CGX_MSG_FIND_SESSION_AUDIT_SESSION_ID       29017
#define CGX_MSG_ESTABLISH_TIMELINE_CONNECTION       29018
#define CGX_MSG_ESTABLISH_XPC_CLIENT_CONNECTION     29019
#define CGX_MSG_ESTABLISH_SCREEN_TELEMETRY          29020
#define CGX_MSG_TB_ACQUIRE                          29021
#define CGX_MSG_TB_RELEASE                          29022
#define CGX_MSG_TB_SET_NOTIFICATION_PORT            29023
#define CGX_MSG_TB_COPY_BY_ID                       29024
#define CGX_MSG_TB_COPY_LIST                        29025
#define CGX_MSG_TB_GET_SURFACE_FOR_INDEX            29026
#define CGX_MSG_TB_CONFIGURE_QUEUE                  29027
#define CGX_MSG_TB_QUERY_STATUS                     29028
#define CGX_MSG_TB_GET_TOTAL_UPDATE_COUNT           29029
#define CGX_MSG_TB_COPY_DISPLAY_INFO_DICTIONARY     29030
#define CGX_MSG_INITIAL_CONFIG_WAS_DEFERRED         29031
#define CGX_MSG_PERFORM_DEFERRED_CONFIG             29032
#define CGX_MSG_DISPLAY_COPY_PRESET                 29033
#define CGX_MSG_DISPLAY_GET_ACTIVE_PRESET_INDEX     29034
#define CGX_MSG_GET_REALTIME_CONSOLE_SHMEM_PORT     29035
#define CGX_MSG_HMD_COPY_DISPLAY_INFO_DICTIONARY    29036
#define CGX_MSG_ESTABLISH_BOOTSTRAP_XPC_SERVICE     29037
#define CGX_MSG_VERIFY_EVENT_AUTH_SIGNATURE         29038
#define CGX_MSG_FETCH_SIGNING_KEY                   29039
#define CGX_MSG_DISPLAY_COPY_ACTIVE_PRESET          29040
#define CGX_MSG_GET_SERVER_PID                      29041

/* Subsystem 30000: CGXServices Routines */
#define CGX_MSG_EVENT_PING                          30000
#define CGX_MSG_SET_UNIVERSAL_OWNER                 30001
#define CGX_MSG_SET_OTHER_UNIVERSAL_CONNECTION      30002
#define CGX_MSG_SET_LOGINWINDOW_CONNECTION          30003
#define CGX_MSG_SET_LOGIN_NAME_AND_PARAMS           30004
#define CGX_MSG_TERMINATE_WINDOW                    30005
#define CGX_MSG_MOVE_WINDOW                         30006
#define CGX_MSG_MOVE_WINDOW_MATCHING_DISPLAY_SEED   30007
#define CGX_MSG_ORDER_WINDOW                        30010
#define CGX_MSG_ORDER_WINDOW_LIST                   30011
#define CGX_MSG_SET_WINDOW_LEVEL                    30012
#define CGX_MSG_GET_WINDOW_LEVEL                    30013
#define CGX_MSG_FIND_WINDOW                         30014
#define CGX_MSG_SET_WINDOW_OPAQUE_SHAPE             30025
#define CGX_MSG_SET_WINDOW_CLIP_SHAPE               30029
#define CGX_MSG_SET_WINDOW_WARP                     30031
#define CGX_MSG_SET_WINDOW_TRANSFORM_LIST           30032
#define CGX_MSG_SET_WINDOW_TRANSFORM                30033
#define CGX_MSG_GET_WINDOW_TRANSFORM                30034
#define CGX_MSG_SET_WINDOW_LIST_SYSTEM_ALPHA        30040
#define CGX_MSG_SET_WINDOW_LIST_ALPHA               30041
#define CGX_MSG_SET_WINDOW_PROPERTY                 30048
#define CGX_MSG_GET_WINDOW_SNAPPING_RECTS2          30064
#define CGX_MSG_GET_WINDOW_LIST                     30067
#define CGX_MSG_TRANSACTION_COMMIT_BATCH            30310
#define CGX_MSG_COPY_SPACES                         30324
#define CGX_MSG_COPY_SPACES_FOR_WINDOWS             30325
#define CGX_MSG_SPACE_CREATE                        30328
#define CGX_MSG_SPACE_DESTROY                       30329
#define CGX_MSG_SPACE_COPY_NAME                     30333
#define CGX_MSG_SPACE_SET_NAME                      30334
#define CGX_MSG_SPACE_ADD_OWNER                     30341
#define CGX_MSG_SPACE_REMOVE_OWNER                  30342
#define CGX_MSG_SPACE_SET_SHAPE                     30344
#define CGX_MSG_SPACE_SET_TRANSFORM                 30346
#define CGX_MSG_SPACE_GET_ABSOLUTE_LEVEL            30347
#define CGX_MSG_SPACE_SET_ABSOLUTE_LEVEL            30348
#define CGX_MSG_SPACE_SET_FRONT_PSN                 30351
#define CGX_MSG_COPY_MANAGED_DISPLAY_SPACES         30356
#define CGX_MSG_MANAGED_DISPLAY_SET_CURRENT_SPACE   30359
#define CGX_MSG_MOVE_WINDOWS_TO_MANAGED_SPACE       30374
#define CGX_MSG_SPACE_CREATE_TILE                   30414
#define CGX_MSG_SPACE_TILE_MOVE_TO_SPACE_AT_INDEX   30418
#define CGX_MSG_SPACE_MOVE_SPACERS_TO_POINT         30421
#define CGX_MSG_ORDER_WINDOW_LIST_WITH_GROUPS       30426
#define CGX_MSG_TRANSACTION_COMMIT_ASYNC            30429
#define CGX_MSG_TRANSACTION_COMMIT_SYNC             30430
#define CGX_MSG_TRANSACTION_COMMIT_SYNC_REPLY       30530
#define CGX_MSG_SPACE_ADD_AND_REMOVE                30432
#define CGX_MSG_SPACE_SET_ALPHA                     30443
#define CGX_MSG_WINDOW_QUERY                        30474
#define CGX_MSG_SET_TRANSACTION_COMPLETION          30568
#define CGX_MSG_GET_WINDOW_TRANSFORM_3D             30572
#define CGX_MSG_GET_AVAILABLE_DISPLAY_WALL_GROUPS   30621
#define CGX_MSG_WINDOW_REGISTER_SYSTEM_GESTURES     30645

/* Subsystem 32000: CGXWindowServer Routines */
#define CGX_MSG_NEW_CONNECTION_PORT                 32000
#define CGX_MSG_CONNECTION_GET_PID_VERSION          32001
#define CGX_MSG_GET_LOGIN_NAME                      32002
#define CGX_MSG_GET_DEBUG_OPTIONS                   32003
#define CGX_MSG_SAVE_CONFIGURATION                  32004
#define CGX_MSG_GL_COMPOSITOR_SETTINGS              32005
#define CGX_MSG_GET_EVENT_SHMEM                     32006
#define CGX_MSG_GET_REALTIME_DISPLAY_INFO_SHMEM     32007
#define CGX_MSG_SAVE_PER_USER_CONFIG                32008
#define CGX_MSG_SET_PER_USER_CONFIG                 32009
#define CGX_MSG_INITIAL_ENABLE_DISPLAY_UPDATES      32010
#define CGX_MSG_GET_SYMBOLIC_HOTKEY_VALUE           32011
#define CGX_MSG_SET_SYMBOLIC_HOTKEY_VALUE           32012
#define CGX_MSG_IS_SYMBOLIC_HOTKEY_ENABLED          32013
#define CGX_MSG_SET_SYMBOLIC_HOTKEY_ENABLED         32014
#define CGX_MSG_GET_SYMBOLIC_HOTKEY_VALUES_STATES   32015
#define CGX_MSG_HIDE_CURSOR                         32016
#define CGX_MSG_SHOW_CURSOR                         32017
#define CGX_MSG_OBSCURE_CURSOR                      32018
#define CGX_MSG_REVEAL_CURSOR                       32019
#define CGX_MSG_GET_SYMBOLIC_HOTKEY_REPRESENTATION  32022
#define CGX_MSG_SET_SYMBOLIC_HOTKEY_REPRESENTATION  32023
#define CGX_MSG_GET_SESSION_READ_ONCE_DATA          32024
#define CGX_MSG_POST_FILTERED_EVENT_TAP_DATA        32025
#define CGX_MSG_POST_FILTERED_EVENT_TAP_DATA_SYNC   32026
#define CGX_MSG_POST_FILTERED_EVENT_TAP_DATA_OOL    32027
#define CGX_MSG_PLACE_TAP                           32028
#define CGX_MSG_PLACE_TAP_ON_CONNECTION             32029
#define CGX_MSG_RELEASE_EVENT_TAP                   32030
#define CGX_MSG_ENABLE_EVENT_TAP                    32031
#define CGX_MSG_EVENT_TAP_IS_ENABLED                32032
#define CGX_MSG_EVENT_TAP_SEND_PROCESSED_ACK        32033
#define CGX_MSG_CONNECTIONS_FOR_PSN                 32034
#define CGX_MSG_GET_EVENT_TAP_LIST                  32035
#define CGX_MSG_SET_EVENT_TAP_TIMEOUT               32036
#define CGX_MSG_GET_EVENT_TAP_TIMEOUT               32037
#define CGX_MSG_CREATE_EVENT_SOURCE_STATE           32038
#define CGX_MSG_GET_EVENT_SOURCE_STATE              32039
#define CGX_MSG_SET_EVENT_TAP_OPTION                32040
#define CGX_MSG_COPY_WINDOW_DESCRIPTION_LIST        32041
#define CGX_MSG_WINDOW_LIST_CREATE_DESC_FROM_ARRAY  32042
#define CGX_MSG_WINDOW_LIST_CREATE                  32043
#define CGX_MSG_WINDOW_LIST_CREATE_IMAGE_FROM_ARRAY 32044
#define CGX_MSG_WINDOW_LIST_CREATE_IMAGE            32045
#define CGX_MSG_GET_SYMBOLIC_HOTKEY_REP_LIST        32046
#define CGX_MSG_SET_DEBUG_OPTIONS_PSN               32047
#define CGX_MSG_GET_DISPLAY_MAX_OPENGL_SURFACE_SIZE 32050
#define CGX_MSG_CREATE_WINDOW_DEBUG_INFO            32051
#define CGX_MSG_CREATE_SHADOW_CACHE_DEBUG_INFO      32052
#define CGX_MSG_REGISTER_COLOR_SPACE                32053
#define CGX_MSG_COPY_COLOR_SPACE                    32054
#define CGX_MSG_SET_UPDATE_CLIENT_PIPE              32055
#define CGX_MSG_CONNECTIONS_FOR_PID                 32056
#define CGX_MSG_GET_HID_EVENT_RECORD                32057
#define CGX_MSG_HID_EVENT_RECORD_REPLAY             32058
#define CGX_MSG_SESSION_QUEUE_BARRIER               32059
#define CGX_MSG_WINDOW_ID_ARRAY_DEFAULT_CAPTURABLE  32060
#define CGX_MSG_WINDOW_LIST_DEFAULT_CAPTURABLE      32061
#define CGX_MSG_CONSOLE_SET_UPDATES_ALLOWED         32062
#define CGX_MSG_GET_WINDOW_SERVER_TIMEBASE          32063
#define CGX_MSG_GET_DEBUG_INFO                      32064
#define CGX_MSG_SET_WINDOW_BACKING_OVERRIDE_RES     32065
#define CGX_MSG_SET_ZOOM_ALLOW_CURSOR_CROSS_DISPLAY 32066
#define CGX_MSG_SET_ZOOM_FORCE_LOCK_CURSOR          32067
#define CGX_MSG_SET_WINDOW_PIXEL_DIMENSIONS_HINT    32068
#define CGX_MSG_SET_WINDOW_WANTS_CAPTURE_NOTIF      32070
#define CGX_MSG_SET_GLOBAL_LIGHT_OPTIONS            32071
#define CGX_MSG_COPY_GLOBAL_LIGHT_OPTIONS           32072
#define CGX_MSG_CREATE_USER_ACCESSIBILITY_REPORT    32073

/* Subsystem 33000: WSXServicesRelocated Routines */
#define CGX_MSG_INITIALIZE_GAMMA                    33000
#define CGX_MSG_SET_DISPLAY_ROTATION                33001
#define CGX_MSG_SET_DISPLAY_OPTION                  33002
#define CGX_MSG_ENABLE_AMBIENT_DISPLAY              33003
#define CGX_MSG_IS_AMBIENT_DISPLAY_ENABLED          33004
#define CGX_MSG_SET_DISPLAY_INTENTION               33005
#define CGX_MSG_SET_DISPLAY_INTENTION_WIPER         33006
#define CGX_MSG_SET_DISPLAY_TRANSFER_BY_TABLE       33007
#define CGX_MSG_SET_DISPLAY_TRANSFER_BY_FORMULA     33008
#define CGX_MSG_COMPLETE_DISPLAY_CONFIGURATION      33009
#define CGX_MSG_DISPLAY_VISUAL_BELL                 33010
#define CGX_MSG_SET_DISPLAY_BRIGHTNESS              33011
#define CGX_MSG_GET_DISPLAY_BRIGHTNESS              33012
#define CGX_MSG_GET_DISPLAY_MAXIMUM_HDR_VALUE       33013
#define CGX_MSG_ENABLE_HDR                          33014
#define CGX_MSG_IS_HDR_ENABLED                      33015
#define CGX_MSG_IS_HDR_SUPPORTED                    33016
#define CGX_MSG_ACQUIRE_DISPLAY_FADE_RESERVATION    33017
#define CGX_MSG_RELEASE_DISPLAY_FADE_RESERVATION    33018
#define CGX_MSG_DISPLAY_FADE                        33019
#define CGX_MSG_SET_DISPLAY_CONTRAST                33020
#define CGX_MSG_SET_DISPLAY_COLOR_PROFILE           33021
#define CGX_MSG_SET_DISPLAY_COLOR_PROFILE_TRANSFER  33022
#define CGX_MSG_DISPLAY_GET_REFRESH_TIMING          33023
#define CGX_MSG_AIR_DISPLAY_ONLINE                  33024
#define CGX_MSG_AIR_DISPLAY_OFFLINE                 33025
#define CGX_MSG_MACHINE_SUPPORTS_LOW_POWER_VIDEO    33026
#define CGX_MSG_COPY_DISPLAY_INFO_DICTIONARY        33027
#define CGX_MSG_MAIN_DISPLAY_BOUNDS_IGNORING_CAP    33028

/* Subsystem 34000: WSXServerRelocated Routines */
#define CGX_MSG_GET_SIZE_OF_DISPLAY_TRANSFER        34000
#define CGX_MSG_GET_DISPLAY_TRANSFER_BY_TABLE       34001
#define CGX_MSG_GET_DISPLAY_TRANSFER_BY_FORMULA     34002
#define CGX_MSG_GET_DISPLAY_SYSTEM_STATE            34003
#define CGX_MSG_SERVICE_FOR_DISPLAY_NUMBER          34004
#define CGX_MSG_ACCELERATOR_FOR_DISPLAY_NUMBER      34005
#define CGX_MSG_GET_DISPLAY_SHMEM                   34006
#define CGX_MSG_INVOKE_77298158                     34007
#define CGX_MSG_ACCELERATOR_FOR_HMD                 34008
#define CGX_MSG_INVOKE_74155833                     34009

/* Subsystem 35000: DDXCGXHMD Routines */
#define CGX_MSG_HMD_NEXT_DRAWABLE                   35000
#define CGX_MSG_HMD_PRESENT                         35001
#define CGX_MSG_HMD_SET_WORK_INTERVAL               35002
#define CGX_MSG_HMD_GET_REFRESH_TIMING              35003
#define CGX_MSG_HMD_WAKE_UP                         35004

/* ========================================================================= */
/* 3. Compilable Mach Message Header and Payload Structures                  */
/* ========================================================================= */

/* Standard MIG Simple Status/Error Reply (36 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
} OmniMIGReplyHeader;

/* MsgID 32000: _XNewConnectionPort Request (Complex, 2 Port Descriptors) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 2 */
    mach_msg_port_descriptor_t event_port;  /* 12 bytes: client event receive right */
    mach_msg_port_descriptor_t death_port;  /* 12 bytes: client death watch port */
    NDR_record_t               ndr;         /*  8 bytes */
    uint32_t                   client_pid;  /*  4 bytes */
    uint32_t                   name_len;    /*  4 bytes */
    char                       name[1024];  /* Inline client bundle string */
} CGXNewConnectionRequest;

/* MsgID 32000: _XNewConnectionPort Reply (Complex, 1 Port Descriptor) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t conn_port;   /* 12 bytes: server connection port */
    NDR_record_t               ndr;         /*  8 bytes */
    uint32_t                   cid;         /*  4 bytes: allocated connection ID */
    kern_return_t              retCode;     /*  4 bytes */
} CGXNewConnectionReply;

/* MsgID 30001: _XSetUniversalOwner Request (Simple, 32 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes: remote = connection_port */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXSetUniversalOwnerRequest;

/* MsgID 30002: _XSetOtherUniversalConnection Request (Simple, 36 Bytes, One-Way) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes: remote = universal_conn_port */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          target_cid; /*  4 bytes: target connection ID to delegate to */
} CGXSetOtherUniversalConnectionRequest;

/* MsgID 30006: _XMoveWindow Request (Simple, 52 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: window ID */
    CGPoint           origin;     /* 16 bytes: target screen origin (double x, double y) */
} CGXMoveWindowRequest;

/* MsgID 30010: _XOrderWindow Request (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;          /* 24 bytes */
    NDR_record_t      ndr;           /*  8 bytes */
    uint32_t          wid;           /*  4 bytes: target window ID */
    int32_t           order_op;      /*  4 bytes: 1 = above, -1 = below, 0 = out */
    uint32_t          relative_wid;  /*  4 bytes: reference window ID (0 = display top/bottom) */
} CGXOrderWindowRequest;

/* MsgID 30012: _XSetWindowLevel Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: target window ID */
    int32_t           level;      /*  4 bytes: target layer level */
} CGXSetWindowLevelRequest;

/* MsgID 30033: _XSetWindowTransform Request (Simple, 92 Bytes) */
typedef struct {
    mach_msg_header_t  head;      /* 24 bytes */
    NDR_record_t       ndr;       /*  8 bytes */
    uint32_t           wid;       /*  4 bytes: target window ID */
    uint32_t           flags;     /*  4 bytes: transform flags */
    int32_t            reserved;  /*  4 bytes: 0 */
    CGAffineTransform  transform; /* 48 bytes: 6 double values (a, b, c, d, tx, ty) */
} CGXSetWindowTransformRequest;

/* MsgID 30429: _XTransactionCommitAsync Request (Complex, 1 OOL Descriptor) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: remote = connection_port */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: pointer to serialized transaction buffer */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  flags;      /*  4 bytes: transaction commit flags */
    uint64_t                  seed;       /*  8 bytes: transaction display seed */
    uint32_t                  inline_len; /*  4 bytes: auxiliary inline data length */
} CGXTransactionCommitAsyncRequest;

/* MsgID 30430: _XTransactionCommitSync Request (Complex, 1 OOL Descriptor) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: remote = connection_port, local = reply_port */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: pointer to serialized transaction buffer */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  flags;      /*  4 bytes: transaction commit flags */
    uint64_t                  seed;       /*  8 bytes: transaction display seed */
    uint32_t                  inline_len; /*  4 bytes: auxiliary inline data length */
} CGXTransactionCommitSyncRequest;

/* MsgID 30530: _XTransactionCommitSync Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes: remote = client_port */
    NDR_record_t      ndr;        /*  8 bytes */
    uint64_t          commit_seed;/*  8 bytes: committed scene graph seed */
    kern_return_t     retCode;    /*  4 bytes */
} CGXTransactionCommitSyncReply;

/* MsgID 30328: _XSpaceCreate Request (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          type;       /*  4 bytes: space type (1 = user, 2 = fullscreen, 4 = system) */
    uint32_t          options;    /*  4 bytes: space management options */
    uint32_t          reserved;   /*  4 bytes: 0 */
} CGXSpaceCreateRequest;

/* MsgID 30328: _XSpaceCreate Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint64_t          space_id;   /*  8 bytes: allocated managed space ID */
    kern_return_t     retCode;    /*  4 bytes */
} CGXSpaceCreateReply;

/* MsgID 30374: _XMoveWindowsToManagedSpace Request (Complex, 1 OOL Descriptor) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes: array of uint32_t window IDs */
    NDR_record_t              ndr;        /*  8 bytes */
    uint64_t                  space_id;   /*  8 bytes: destination Space ID */
    uint32_t                  wids_count; /*  4 bytes: count of window IDs */
} CGXMoveWindowsToSpaceRequest;

/* MsgID 30645: _XWindowRegisterForSystemGestures Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head;         /* 24 bytes */
    NDR_record_t      ndr;          /*  8 bytes */
    uint32_t          wid;          /*  4 bytes: target window ID */
    uint32_t          gesture_mask; /*  4 bytes: trackpad gesture bitmask */
} CGXRegisterSystemGesturesRequest;

#pragma pack(pop)

#ifdef __cplusplus
}
#endif

#endif /* OMNI_BRIDGE_MACH_MIG_H */
