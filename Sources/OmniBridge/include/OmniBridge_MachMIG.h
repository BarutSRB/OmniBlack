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

typedef char *string_t;
typedef vm_offset_t ool_data_t;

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

typedef OmniMIGReplyHeader OmniMIGSimpleReply;

/* Process Serial Number representation for 64-bit Mach MIG messages */
typedef struct {
    uint32_t highLongOfPSN;
    uint32_t lowLongOfPSN;
} OmniMIGProcessSerialNumber;

/* ========================================================================= */
/* 3.1. Subsystem 29000: CGXRendezvous Structures                            */
/* ========================================================================= */

/* MsgID 29000: _XGetCoreGraphicsServerVersion */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetServerVersionRequest;

typedef struct {
    mach_msg_header_t      head;        /* 24 bytes */
    NDR_record_t           ndr;         /*  8 bytes */
    kern_return_t          retCode;     /*  4 bytes */
    uint32_t               version;     /*  4 bytes: protocol version */
    mach_msg_type_number_t buildStrLen; /*  4 bytes */
    char                   buildStr[64];/* 64 bytes: server build identifier */
} CGXGetServerVersionReply;

/* MsgID 29001: _XCreateSession */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          flags;      /*  4 bytes */
    uint32_t          options;    /*  4 bytes */
    uint8_t           reserved[8];/*  8 bytes */
} CGXCreateSessionRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          sessionID;  /*  4 bytes: allocated session ID */
    kern_return_t     retCode;    /*  4 bytes */
} CGXCreateSessionReply;

/* MsgID 29002: _XCreateSessionWithAuditSessionID */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          asid;       /*  4 bytes: Audit Session ID */
    uint8_t           reserved[8];/*  8 bytes */
} CGXCreateSessionWithAuditSessionIDRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          sessionID;  /*  4 bytes */
    uint32_t          flags;      /*  4 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint8_t           reserved[8];/*  8 bytes */
} CGXCreateSessionWithAuditSessionIDReply;

/* MsgID 29003: _XCopySessionList */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXCopySessionListRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: session ID array */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopySessionListReply;

/* MsgID 29004: _XSessionDeathWatchPort */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t watch_port;  /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
} CGXSessionDeathWatchPortRequest;

typedef OmniMIGSimpleReply CGXSessionDeathWatchPortReply;

/* MsgID 29007: _XSwitchConsoleToSession */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          sessionID;  /*  4 bytes */
} CGXSwitchConsoleToSessionRequest;

typedef OmniMIGSimpleReply CGXSwitchConsoleToSessionReply;

/* MsgID 29008: _XSwitchConsoleToAuditSession */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          asid;       /*  4 bytes */
} CGXSwitchConsoleToAuditSessionRequest;

typedef OmniMIGSimpleReply CGXSwitchConsoleToAuditSessionReply;

/* MsgID 29009: _XSessionFullScreenAppPID */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          sessionID;  /*  4 bytes */
} CGXSessionFullScreenAppPIDRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    int32_t           pid;        /*  4 bytes: fullscreen app PID */
} CGXSessionFullScreenAppPIDReply;

/* MsgID 29010: _XGetSessionPort */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          sessionID;  /*  4 bytes */
} CGXGetSessionPortRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes: session send right */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXGetSessionPortReply;

/* MsgID 29011: _XSetSessionScreenLockWindow */
typedef struct {
    mach_msg_header_t head;                 /* 24 bytes */
    NDR_record_t      ndr;                  /*  8 bytes */
    int32_t           sessionID;            /*  4 bytes */
    uint32_t          screenLockWindowID;   /*  4 bytes: shield window ID */
} CGXSetSessionScreenLockWindowRequest;

/* MsgID 29013: _XSetSessionSwitchCubeAnimation */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    boolean_t         enable;     /*  4 bytes */
} CGXSetSessionSwitchCubeAnimationRequest;

typedef OmniMIGSimpleReply CGXSetSessionSwitchCubeAnimationReply;

/* MsgID 29030: _XTBCopyDisplayInfoDictionary */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          displayID;  /*  4 bytes */
} CGXTBCopyDisplayInfoDictionaryRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: serialized dictionary XML */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXTBCopyDisplayInfoDictionaryReply;

/* MsgID 29031: _XInitialConfigurationWasDeferred */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXInitialConfigurationWasDeferredRequest;

typedef struct {
    mach_msg_header_t head;          /* 24 bytes */
    NDR_record_t      ndr;           /*  8 bytes */
    boolean_t         was_deferred;  /*  4 bytes */
    kern_return_t     retCode;       /*  4 bytes */
} CGXInitialConfigurationWasDeferredReply;

/* MsgID 29035: _XGetRealtimeConsoleDisplayDataShmemPort */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetRealtimeConsoleDisplayDataShmemPortRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes: shmem port */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXGetRealtimeConsoleDisplayDataShmemPortReply;

/* MsgID 29038: _XVerifyEventAuthenticationMessageSignature */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t token_desc; /* 16 bytes: BKSHIDEventAuthenticationMessage */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXVerifyEventAuthSignatureRequest;

typedef OmniMIGSimpleReply CGXVerifyEventAuthSignatureReply;

/* MsgID 29039: _XFetchSigningKey */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXFetchSigningKeyRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t key_desc;   /* 16 bytes: public signing key */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXFetchSigningKeyReply;

/* MsgID 29041: _XGetServerPID */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetServerPIDRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           pid;        /*  4 bytes: WindowServer PID */
    kern_return_t     retCode;    /*  4 bytes */
} CGXGetServerPIDReply;


/* ========================================================================= */
/* 3.2. Subsystem 30000: CGXServices Structures                              */
/* ========================================================================= */

/* MsgID 30000: _XEventPing */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXEventPingRequest;

typedef OmniMIGSimpleReply CGXEventPingReply;

/* MsgID 30001: _XSetUniversalOwner Request (Simple, 32 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes: remote = connection_port */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXSetUniversalOwnerRequest;

typedef OmniMIGSimpleReply CGXSetUniversalOwnerReply;

/* MsgID 30002: _XSetOtherUniversalConnection Request (Simple, 36 Bytes, One-Way) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes: remote = universal_conn_port */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          target_cid; /*  4 bytes: target connection ID to delegate to */
} CGXSetOtherUniversalConnectionRequest;

/* MsgID 30003: _XSetLoginwindowConnection */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t login_port;  /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
} CGXSetLoginwindowConnectionRequest;

typedef OmniMIGSimpleReply CGXSetLoginwindowConnectionReply;

/* MsgID 30004: _XSetLoginNameAndParameters */
typedef struct {
    mach_msg_header_t head;           /* 24 bytes */
    NDR_record_t      ndr;            /*  8 bytes */
    uint32_t          flags;          /*  4 bytes */
    uint32_t          name_len;       /*  4 bytes */
    char              user_name[512]; /* 512 bytes */
} CGXSetLoginNameAndParamsRequest;

typedef OmniMIGSimpleReply CGXSetLoginNameAndParamsReply;

/* MsgID 30005: _XTerminateWindow */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: target window ID */
} CGXTerminateWindowRequest;

typedef OmniMIGSimpleReply CGXTerminateWindowReply;

/* MsgID 30006: _XMoveWindow Request (Simple, 52 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: window ID */
    CGPoint           origin;     /* 16 bytes: target screen origin (double x, double y) */
} CGXMoveWindowRequest;

typedef OmniMIGSimpleReply CGXMoveWindowReply;

/* MsgID 30007: _XMoveWindowMatchingDisplaySeed */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
    CGPoint           origin;     /* 16 bytes */
    uint32_t          seed;       /*  4 bytes: display reconfiguration seed */
} CGXMoveWindowMatchingDisplaySeedRequest;

typedef OmniMIGSimpleReply CGXMoveWindowMatchingDisplaySeedReply;

/* MsgID 30010: _XOrderWindow Request (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;          /* 24 bytes */
    NDR_record_t      ndr;           /*  8 bytes */
    uint32_t          wid;           /*  4 bytes: target window ID */
    int32_t           order_op;      /*  4 bytes: 1 = above, -1 = below, 0 = out */
    uint32_t          relative_wid;  /*  4 bytes: reference window ID (0 = display top/bottom) */
} CGXOrderWindowRequest;

typedef OmniMIGSimpleReply CGXOrderWindowReply;

/* MsgID 30011: _XOrderWindowList */
typedef struct {
    mach_msg_header_t         head;          /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;          /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;     /* 16 bytes: window ID array */
    NDR_record_t              ndr;           /*  8 bytes */
    int32_t                   order_op;      /*  4 bytes */
    uint32_t                  relative_wid;  /*  4 bytes */
    mach_msg_type_number_t    count;         /*  4 bytes */
} CGXOrderWindowListRequest;

typedef OmniMIGSimpleReply CGXOrderWindowListReply;

/* MsgID 30012: _XSetWindowLevel Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: target window ID */
    int32_t           level;      /*  4 bytes: target layer level */
} CGXSetWindowLevelRequest;

typedef OmniMIGSimpleReply CGXSetWindowLevelReply;

/* MsgID 30013: _XGetWindowLevel */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} CGXGetWindowLevelRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           level;      /*  4 bytes: window level tier */
    kern_return_t     retCode;    /*  4 bytes */
} CGXGetWindowLevelReply;

/* MsgID 30014: _XFindWindow */
typedef struct {
    mach_msg_header_t head;          /* 24 bytes */
    NDR_record_t      ndr;           /*  8 bytes */
    uint32_t          targetSpace;   /*  4 bytes */
    uint32_t          searchFlags;   /*  4 bytes */
    float             x;             /*  4 bytes */
    float             y;             /*  4 bytes */
} CGXFindWindowRequest;

typedef struct {
    mach_msg_header_t head;              /* 24 bytes */
    NDR_record_t      ndr;               /*  8 bytes */
    kern_return_t     retCode;           /*  4 bytes */
    uint32_t          hitWindowID;       /*  4 bytes: frontmost window hit */
    int32_t           ownerConnectionID; /*  4 bytes: owning client CID */
    float             localX;            /*  4 bytes: local point X */
    float             localY;            /*  4 bytes: local point Y */
} CGXFindWindowReply;

/* MsgID 30025: _XSetWindowOpaqueShape */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t shape_desc; /* 16 bytes: serialized shape region */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  wid;        /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXSetWindowOpaqueShapeRequest;

typedef OmniMIGSimpleReply CGXSetWindowOpaqueShapeReply;

/* MsgID 30029: _XSetWindowClipShape */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t shape_desc; /* 16 bytes: serialized clip region */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  wid;        /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXSetWindowClipShapeRequest;

typedef OmniMIGSimpleReply CGXSetWindowClipShapeReply;

/* MsgID 30033: _XSetWindowTransform Request (Simple, 92 Bytes) */
typedef struct {
    mach_msg_header_t  head;      /* 24 bytes */
    NDR_record_t       ndr;       /*  8 bytes */
    uint32_t           wid;       /*  4 bytes: target window ID */
    uint32_t           flags;     /*  4 bytes: transform flags */
    int32_t            reserved;  /*  4 bytes: 0 */
    CGAffineTransform  transform; /* 48 bytes: 6 double values (a, b, c, d, tx, ty) */
} CGXSetWindowTransformRequest;

typedef OmniMIGSimpleReply CGXSetWindowTransformReply;

/* MsgID 30034: _XGetWindowTransform */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} CGXGetWindowTransformRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          pad;        /*  4 bytes */
    CGAffineTransform transform;  /* 48 bytes */
} CGXGetWindowTransformReply;

/* MsgID 30040: _XSetWindowListSystemAlpha */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    float                     alpha;      /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXSetWindowListSystemAlphaRequest;

typedef OmniMIGSimpleReply CGXSetWindowListSystemAlphaReply;

/* MsgID 30041: _XSetWindowListAlpha */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    float                     alpha;      /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXSetWindowListAlphaRequest;

typedef OmniMIGSimpleReply CGXSetWindowListAlphaReply;

/* MsgID 30048: _XSetWindowProperty */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t val_desc;   /* 16 bytes: property value data */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  wid;        /*  4 bytes */
    mach_msg_type_number_t    keyLen;     /*  4 bytes */
    char                      key[64];    /* 64 bytes */
    mach_msg_type_number_t    valCount;   /*  4 bytes */
} CGXSetWindowPropertyRequest;

typedef OmniMIGSimpleReply CGXSetWindowPropertyReply;

/* MsgID 30067: _XGetWindowList */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          options;    /*  4 bytes */
    uint32_t          count;      /*  4 bytes */
} CGXGetWindowListRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes: array of uint32_t window IDs */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    wids_count; /*  4 bytes */
} CGXGetWindowListReply;

/* MsgID 30088: _XSetMouseFocusWindow */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes: target window ID to focus (0 = clear) */
} CGXSetMouseFocusWindowRequest;

/* MsgID 30124: _XWarpCursorPosition */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    float             x;          /*  4 bytes: global display coordinate X */
    float             y;          /*  4 bytes: global display coordinate Y */
} CGXWarpCursorPositionRequest;

typedef OmniMIGSimpleReply CGXWarpCursorPositionReply;

/* MsgID 30310: _XTransactionCommitBatch */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t batch_desc; /* 16 bytes: serialized transaction byte stream */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  flags;      /*  4 bytes */
} CGXTransactionCommitBatchRequest;

typedef OmniMIGSimpleReply CGXTransactionCommitBatchReply;

/* MsgID 30324: _XCopySpaces */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          options;    /*  4 bytes */
} CGXCopySpacesRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: spaces array */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopySpacesReply;

/* MsgID 30325: _XCopySpacesForWindows */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    int32_t                   selector;   /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopySpacesForWindowsRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopySpacesForWindowsReply;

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

/* MsgID 30329: _XSpaceDestroy */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint64_t          space_id;   /*  8 bytes */
} CGXSpaceDestroyRequest;

typedef OmniMIGSimpleReply CGXSpaceDestroyReply;

/* MsgID 30346: _XSpaceSetTransform */
typedef struct {
    mach_msg_header_t  head;      /* 24 bytes */
    NDR_record_t       ndr;       /*  8 bytes */
    uint64_t           space_id;  /*  8 bytes */
    uint32_t           flags;     /*  4 bytes */
    CGAffineTransform  transform; /* 48 bytes */
} CGXSpaceSetTransformRequest;

typedef OmniMIGSimpleReply CGXSpaceSetTransformReply;

/* MsgID 30351: _XSpaceSetFrontPSN */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes */
    NDR_record_t               ndr;       /*  8 bytes */
    uint64_t                   space_id;  /*  8 bytes */
    OmniMIGProcessSerialNumber psn;       /*  8 bytes */
} CGXSpaceSetFrontPSNRequest;

typedef OmniMIGSimpleReply CGXSpaceSetFrontPSNReply;

/* MsgID 30356: _XCopyManagedDisplaySpaces */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXCopyManagedDisplaySpacesRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: serialized dictionary XML */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopyManagedDisplaySpacesReply;

/* MsgID 30359: _XManagedDisplaySetCurrentSpace */
typedef struct {
    mach_msg_header_t head;              /* 24 bytes */
    NDR_record_t      ndr;               /*  8 bytes */
    uint64_t          space_id;          /*  8 bytes */
    uint8_t           displayUUID[16];   /* 16 bytes */
} CGXManagedDisplaySetCurrentSpaceRequest;

typedef OmniMIGSimpleReply CGXManagedDisplaySetCurrentSpaceReply;

/* MsgID 30374: _XMoveWindowsToManagedSpace Request (Complex, 1 OOL Descriptor) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes: array of uint32_t window IDs */
    NDR_record_t              ndr;        /*  8 bytes */
    uint64_t                  space_id;   /*  8 bytes: destination Space ID */
    uint32_t                  wids_count; /*  4 bytes: count of window IDs */
} CGXMoveWindowsToSpaceRequest;

typedef OmniMIGSimpleReply CGXMoveWindowsToSpaceReply;

/* MsgID 30414: _XSpaceCreateTile */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          options;    /*  4 bytes */
    uint32_t          reserved;   /*  4 bytes */
} CGXSpaceCreateTileRequest;

typedef struct {
    mach_msg_header_t head;           /* 24 bytes */
    NDR_record_t      ndr;            /*  8 bytes */
    uint64_t          tile_space_id;  /*  8 bytes */
    kern_return_t     retCode;        /*  4 bytes */
} CGXSpaceCreateTileReply;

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

/* MsgID 30443: _XSpaceSetAlpha */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint64_t          space_id;   /*  8 bytes */
    float             alpha;      /*  4 bytes */
} CGXSpaceSetAlphaRequest;

typedef OmniMIGSimpleReply CGXSpaceSetAlphaReply;

/* MsgID 30474: _XWindowQuery */
typedef struct {
    mach_msg_header_t         head;          /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;          /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;     /* 16 bytes */
    NDR_record_t              ndr;           /*  8 bytes */
    uint32_t                  query_options; /*  4 bytes */
    mach_msg_type_number_t    count;         /*  4 bytes */
} CGXWindowQueryRequest;

typedef struct {
    mach_msg_header_t         head;          /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;          /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t reply_desc;    /* 16 bytes: serialized query records */
    NDR_record_t              ndr;           /*  8 bytes */
    mach_msg_type_number_t    count;         /*  4 bytes */
} CGXWindowQueryReply;

/* MsgID 30572: _XGetWindowTransform3D */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} CGXGetWindowTransform3DRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          pad;        /*  4 bytes */
    double            m[16];      /* 128 bytes: 4x4 matrix (CATransform3D) */
} CGXGetWindowTransform3DReply;

/* MsgID 30598: _XTakeMouseFocusTracking */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    boolean_t         enable;     /*  4 bytes */
    int32_t           a, b, c, d, e; /* 20 bytes */
} CGXTakeMouseFocusTrackingRequest;

typedef OmniMIGSimpleReply CGXTakeMouseFocusTrackingReply;

/* MsgID 30645: _XWindowRegisterForSystemGestures Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head;         /* 24 bytes */
    NDR_record_t      ndr;          /*  8 bytes */
    uint32_t          wid;          /*  4 bytes: target window ID */
    uint32_t          gesture_mask; /*  4 bytes: trackpad gesture bitmask */
} CGXRegisterSystemGesturesRequest;

typedef OmniMIGSimpleReply CGXRegisterSystemGesturesReply;


/* ========================================================================= */
/* 3.3. Subsystem 32000: CGXWindowServer Structures                          */
/* ========================================================================= */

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

/* MsgID 32001: _XConnectionGetPIDAndVersion */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXConnectionGetPIDAndVersionRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           pid;        /*  4 bytes */
    uint32_t          version;    /*  4 bytes */
    kern_return_t     retCode;    /*  4 bytes */
} CGXConnectionGetPIDAndVersionReply;

/* MsgID 32002: _XGetLoginName */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetLoginNameRequest;

typedef struct {
    mach_msg_header_t head;           /* 24 bytes */
    NDR_record_t      ndr;            /*  8 bytes */
    kern_return_t     retCode;        /*  4 bytes */
    uint32_t          nameLen;        /*  4 bytes */
    char              loginName[256]; /* 256 bytes */
} CGXGetLoginNameReply;

/* MsgID 32006: _XGetEventShmem */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetEventShmemRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t shmem_port;  /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXGetEventShmemReply;

/* MsgID 32007: _XGetRealtimeDisplayInfoShmem */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetRealtimeDisplayInfoShmemRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t shmem_port;  /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXGetRealtimeDisplayInfoShmemReply;

/* MsgID 32008: _XSavePerUserConfigurationData */
typedef struct {
    mach_msg_header_t         head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t config_desc; /* 16 bytes */
    NDR_record_t              ndr;         /*  8 bytes */
    mach_msg_type_number_t    count;       /*  4 bytes */
} CGXSavePerUserConfigDataRequest;

typedef OmniMIGSimpleReply CGXSavePerUserConfigDataReply;

/* MsgID 32010: _XInitialEnableOfDisplayUpdates */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          flags;      /*  4 bytes */
} CGXInitialEnableOfDisplayUpdatesRequest;

typedef OmniMIGSimpleReply CGXInitialEnableOfDisplayUpdatesReply;

/* MsgID 32011: _XGetSymbolicHotKeyValue */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          hotkeyID;   /*  4 bytes */
} CGXGetSymbolicHotKeyValueRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          keycode;    /*  4 bytes */
    uint32_t          modifiers;  /*  4 bytes */
} CGXGetSymbolicHotKeyValueReply;

/* MsgID 32012: _XSetSymbolicHotKeyValue */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          hotkeyID;   /*  4 bytes */
    uint32_t          keycode;    /*  4 bytes */
    uint32_t          modifiers;  /*  4 bytes */
} CGXSetSymbolicHotKeyValueRequest;

typedef OmniMIGSimpleReply CGXSetSymbolicHotKeyValueReply;

/* MsgID 32013: _XIsSymbolicHotKeyEnabled */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          hotkeyID;   /*  4 bytes */
} CGXIsSymbolicHotKeyEnabledRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    boolean_t         enabled;    /*  4 bytes */
} CGXIsSymbolicHotKeyEnabledReply;

/* MsgID 32014: _XSetSymbolicHotKeyEnabled */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          hotkeyID;   /*  4 bytes */
    boolean_t         enabled;    /*  4 bytes */
} CGXSetSymbolicHotKeyEnabledRequest;

typedef OmniMIGSimpleReply CGXSetSymbolicHotKeyEnabledReply;

/* MsgID 32015: _XGetSymbolicHotKeyValuesAndStates */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t ids_desc;   /* 16 bytes: hotkey ID array */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXGetSymbolicHotKeyValuesAndStatesRequest;

typedef struct {
    mach_msg_header_t         head;            /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;            /*  4 bytes: descriptor_count = 3 */
    mach_msg_ool_descriptor_t keycodes_desc;   /* 16 bytes */
    mach_msg_ool_descriptor_t modifiers_desc;  /* 16 bytes */
    mach_msg_ool_descriptor_t states_desc;     /* 16 bytes */
    NDR_record_t              ndr;             /*  8 bytes */
    kern_return_t             retCode;         /*  4 bytes */
    mach_msg_type_number_t    count;           /*  4 bytes */
} CGXGetSymbolicHotKeyValuesAndStatesReply;

/* MsgID 32016: _XHideCursor / 32017: _XShowCursor / 32018: _XObscureCursor / 32019: _XRevealCursor */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXHideCursorRequest;

typedef OmniMIGSimpleReply CGXHideCursorReply;
typedef CGXHideCursorRequest CGXShowCursorRequest;
typedef OmniMIGSimpleReply CGXShowCursorReply;
typedef CGXHideCursorRequest CGXObscureCursorRequest;
typedef OmniMIGSimpleReply CGXObscureCursorReply;
typedef CGXHideCursorRequest CGXRevealCursorRequest;
typedef OmniMIGSimpleReply CGXRevealCursorReply;

/* MsgID 32028: _XPlaceTap */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          location;    /*  4 bytes */
    uint32_t          placement;   /*  4 bytes */
    uint32_t          options;     /*  4 bytes */
    uint32_t          pad;         /*  4 bytes */
    uint64_t          events_mask; /*  8 bytes */
} CGXPlaceTapRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t tap_port;    /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXPlaceTapReply;

/* MsgID 32030: _XReleaseEventTap */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t tap_port;    /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
} CGXReleaseEventTapRequest;

typedef OmniMIGSimpleReply CGXReleaseEventTapReply;

/* MsgID 32031: _XEnableEventTap */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t tap_port;    /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    boolean_t                  enable;      /*  4 bytes */
} CGXEnableEventTapRequest;

typedef OmniMIGSimpleReply CGXEnableEventTapReply;

/* MsgID 32036: _XSetEventTapTimeout */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t tap_port;    /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    uint32_t                   timeout;     /*  4 bytes: 0 = immune */
} CGXSetEventTapTimeoutRequest;

typedef OmniMIGSimpleReply CGXSetEventTapTimeoutReply;

/* MsgID 32041: _XCopyWindowDescriptionList */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  options;    /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopyWindowDescriptionListRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t desc_list;  /* 16 bytes: serialized dictionaries */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXCopyWindowDescriptionListReply;

/* MsgID 32044: _XWindowListCreateImageFromArray */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 2 */
    mach_msg_ool_descriptor_t wids_desc;  /* 16 bytes */
    mach_msg_ool_descriptor_t rect_desc;  /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  options;    /*  4 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXWindowListCreateImageFromArrayRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t img_desc;   /* 16 bytes: captured image data */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXWindowListCreateImageFromArrayReply;

/* MsgID 32056: _XConnectionsForPID */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           pid;        /*  4 bytes */
} CGXConnectionsForPIDRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t cids_desc;  /* 16 bytes: connection ID array */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    count;      /*  4 bytes */
} CGXConnectionsForPIDReply;

/* MsgID 32063: _XGetWindowServerTimebase */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
} CGXGetWindowServerTimebaseRequest;

typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          numer;      /*  4 bytes: timebase numerator */
    uint32_t          denom;      /*  4 bytes: timebase denominator */
} CGXGetWindowServerTimebaseReply;

/* MsgID 32065: _XSetWindowBackingStoreOverrideResolution */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          wid;         /*  4 bytes */
    uint32_t          scaleFactor; /*  4 bytes: e.g. 1 or 2 */
} CGXSetWindowBackingStoreOverrideResolutionRequest;

typedef OmniMIGSimpleReply CGXSetWindowBackingStoreOverrideResolutionReply;


/* ========================================================================= */
/* 3.4. Subsystem 33000: ServicesRelocated Structures                        */
/* ========================================================================= */

/* MsgID 33009: _XCompleteDisplayConfiguration */
typedef struct {
    mach_msg_header_t         head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t config_desc; /* 16 bytes: configuration record */
    NDR_record_t              ndr;         /*  8 bytes */
    uint32_t                  option;      /*  4 bytes: 1 = session, 2 = perm */
    mach_msg_type_number_t    count;       /*  4 bytes */
} CGXCompleteDisplayConfigurationRequest;

typedef OmniMIGSimpleReply CGXCompleteDisplayConfigurationReply;

/* MsgID 33011: _XSetDisplayBrightness */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
    uint32_t          brightness;  /*  4 bytes: scaled 0..1000 */
} CGXSetDisplayBrightnessRequest;

typedef OmniMIGSimpleReply CGXSetDisplayBrightnessReply;

/* MsgID 33012: _XGetDisplayBrightness */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXGetDisplayBrightnessRequest;

typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes */
    uint32_t          brightness;  /*  4 bytes */
} CGXGetDisplayBrightnessReply;

/* MsgID 33023: _XDisplayGetRefreshTiming */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXDisplayGetRefreshTimingRequest;

typedef struct {
    mach_msg_header_t         head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t           body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_ool_descriptor_t timing_desc; /* 16 bytes: SLSDisplayRefreshTiming */
    NDR_record_t              ndr;         /*  8 bytes */
    kern_return_t             retCode;     /*  4 bytes */
    mach_msg_type_number_t    count;       /*  4 bytes */
} CGXDisplayGetRefreshTimingReply;


/* ========================================================================= */
/* 3.5. Subsystem 34000: ServerRelocated Structures                          */
/* ========================================================================= */

/* MsgID 34000: _XGetSizeOfDisplayTransfer */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXGetSizeOfDisplayTransferRequest;

typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes */
    uint32_t          size;        /*  4 bytes */
} CGXGetSizeOfDisplayTransferReply;

/* MsgID 34004: _XServiceForDisplayNumber */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXServiceForDisplayNumberRequest;

typedef struct {
    mach_msg_header_t          head;         /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;         /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t service_port; /* 12 bytes: io_service_t */
    NDR_record_t               ndr;          /*  8 bytes */
    kern_return_t              retCode;      /*  4 bytes */
} CGXServiceForDisplayNumberReply;

/* MsgID 34005: _XAcceleratorForDisplayNumber */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXAcceleratorForDisplayNumberRequest;

typedef struct {
    mach_msg_header_t          head;       /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;       /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t accel_port; /* 12 bytes: io_connect_t */
    NDR_record_t               ndr;        /*  8 bytes */
    kern_return_t              retCode;    /*  4 bytes */
} CGXAcceleratorForDisplayNumberReply;

/* MsgID 34006: _XGetDisplayShmem */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXGetDisplayShmemRequest;

typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (COMPLEX) */
    mach_msg_body_t            body;        /*  4 bytes: descriptor_count = 1 */
    mach_msg_port_descriptor_t shmem_port;  /* 12 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    kern_return_t              retCode;     /*  4 bytes */
} CGXGetDisplayShmemReply;


/* ========================================================================= */
/* 3.6. Subsystem 35000: DDXCGXHMD Structures                                */
/* ========================================================================= */

/* MsgID 35000: _XHMDNextDrawable */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXHMDNextDrawableRequest;

typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes */
    uint32_t          drawableID;  /*  4 bytes */
    uint32_t          surfaceID;   /*  4 bytes */
} CGXHMDNextDrawableReply;

/* MsgID 35001: _XHMDPresent */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
    uint32_t          drawableID;  /*  4 bytes */
    uint32_t          flags;       /*  4 bytes */
} CGXHMDPresentRequest;

typedef OmniMIGSimpleReply CGXHMDPresentReply;

/* MsgID 35003: _XHMDGetRefreshTiming */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXHMDGetRefreshTimingRequest;

typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes */
    uint64_t          timestamp;   /*  8 bytes */
    uint64_t          duration;    /*  8 bytes */
} CGXHMDGetRefreshTimingReply;

/* MsgID 35004: _XHMDWakeUp */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    uint32_t          displayID;   /*  4 bytes */
} CGXHMDWakeUpRequest;

typedef OmniMIGSimpleReply CGXHMDWakeUpReply;

/* ========================================================================= */
/* 4. Subsystem 96500: com.apple.dock.server Mach MIG Structures             */
/*    Active Routines (96500–96550) from Dock.app Disassembly                */
/* ========================================================================= */

/* 96500: SetItemTitle Request (Complex, 1 OOL Descriptor, 60 Bytes) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t title_desc; /* 16 bytes: address, deallocate, type=1 (0x1C..0x2B) */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    uint32_t                  wid;        /*  4 bytes: Window ID (0x34..0x37) */
    mach_msg_type_number_t    titleCnt;   /*  4 bytes: Byte length of title (0x38..0x3B) */
} OmniMIGSetItemTitleRequest;

/* 96501: BounceAppTile Request (String variant, variable size) */
typedef struct {
    mach_msg_header_t      head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t           ndr;            /*  8 bytes (0x18..0x1F) */
    uint32_t               unused_pad;     /*  4 bytes (0x20..0x23) */
    mach_msg_type_number_t bundleIdLen;    /*  4 bytes (0x24..0x27) */
    char                   bundleId[1024]; /* Variable string starting at offset 0x28 */
} OmniMIGBounceAppTileRequest;

/* 96501: BounceAppTile Request (PSN variant, 44 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;         /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;         /*  8 bytes (0x20..0x27) */
    int32_t                    bounce_type; /*  4 bytes (0x28..0x2B) */
} OmniMIGBounceAppTilePSNRequest;

/* 96504: SetDragStatus Request (Simple, 48 Bytes) */
typedef struct {
    mach_msg_header_t          head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;            /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;            /*  8 bytes (0x20..0x27) */
    int32_t                    message;        /*  4 bytes (0x28..0x2B) */
    int32_t                    window_changed; /*  4 bytes (0x2C..0x2F) */
} OmniMIGSetDragStatusRequest;

/* 96505: CopyPreferences Request (Complex, 1 OOL Descriptor, 56 Bytes) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;       /*  4 bytes (0x18..0x1B) */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes (0x1C..0x2B) */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    uint32_t                  flags;      /*  4 bytes (0x34..0x37) */
} OmniMIGCopyPreferencesRequest;

/* 96505: CopyPreferences Reply (Complex, 1 OOL Descriptor, 56 Bytes)
 * In Mach MIG complex replies returning OOL data, retCode is omitted on success (KERN_SUCCESS is implicit).
 */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17): msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes (0x18..0x1B): msgh_descriptor_count = 1 */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes (0x1C..0x2B): pointer to XML plist buffer */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes (0x34..0x37): size of serialized XML */
} OmniMIGCopyPreferencesReply;            /* Total: exactly 56 bytes (0x38) */

/* 96506: SetPreferences Request (Complex, 1 OOL Descriptor, 56 Bytes) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes: pointer to XML plist buffer (0x1C..0x2B) */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes: byte count (0x34..0x37) */
} OmniMIGSetPreferencesRequest;

/* 96507: MinimizeWindowWithTitle Request (Complex, 1 OOL Descriptor, 72 Bytes) */
typedef struct {
    mach_msg_header_t          head;           /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;           /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  title_desc;     /* 16 bytes: address, flags, size (0x1C..0x2B) */
    NDR_record_t               ndr;            /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;            /*  8 bytes (0x34..0x3B) */
    uint32_t                   wid;            /*  4 bytes: Window ID (0x3C..0x3F) */
    mach_msg_type_number_t     titleCnt;       /*  4 bytes: Title byte length (0x40..0x43) */
    uint32_t                   transaction_id; /*  4 bytes: WindowServer transaction ID (0x44..0x47) */
} OmniMIGMinimizeWindowRequest;

/* 96508: MinimizeManyWindowsWithTitle Request (Complex, 1 OOL Descriptor, 68 Bytes) */
typedef struct {
    mach_msg_header_t          head;           /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;           /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  wids_desc;      /* 16 bytes: address, size, flags (0x1C..0x2B) */
    NDR_record_t               ndr;            /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;            /*  8 bytes (0x34..0x3B) */
    mach_msg_type_number_t     widsCnt;        /*  4 bytes: count of window IDs (0x3C..0x3F) */
    uint32_t                   transaction_id; /*  4 bytes: WindowServer transaction ID (0x40..0x43) */
} OmniMIGMinimizeManyWindowsRequest;

/* 96509: RestoreWindowWithOrder Request (Simple, 56 Bytes) */
typedef struct {
    mach_msg_header_t          head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;            /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;            /*  8 bytes: owning application PSN (0x20..0x27) */
    uint32_t                   wid;            /*  4 bytes: Target Window ID to restore (0x28..0x2B) */
    uint32_t                   order_window;   /*  4 bytes: Relative reference Window ID (0x2C..0x2F) */
    int32_t                    operation;      /*  4 bytes: 1 = above, -1 = below, 0 = out (0x30..0x33) */
    uint32_t                   transaction_id; /*  4 bytes: WindowServer transaction ID (0x34..0x37) */
} OmniMIGRestoreWindowRequest;

/* 96511: RemoveWindow Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    uint32_t          wid;  /*  4 bytes (0x20..0x23) */
} OmniMIGRemoveWindowRequest;

/* 96512: UpdateWindow Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    uint32_t          wid;  /*  4 bytes (0x20..0x23) */
} OmniMIGUpdateWindowRequest;

/* 96515: RestoreItemAsync Request (Complex, 1 Port Descriptor, 52 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t notify_port; /* 12 bytes (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    uint32_t                   wid;         /*  4 bytes (0x30..0x33) */
} OmniMIGRestoreItemAsyncRequest;

/* 96516: GetSpecialPort Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           id;   /*  4 bytes (0x20..0x23) */
} OmniMIGGetSpecialPortRequest;

/* 96516: GetSpecialPort Reply (Complex, 1 Port Descriptor, 40 Bytes)
 * In Mach MIG complex replies returning a port right, retCode is omitted on success (KERN_SUCCESS is implicit).
 */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes (0x00..0x17): msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t            body;      /*  4 bytes (0x18..0x1B): msgh_descriptor_count = 1 */
    mach_msg_port_descriptor_t port_desc; /* 12 bytes (0x1C..0x27): Mach send right */
} OmniMIGGetSpecialPortReply;             /* Total: exactly 40 bytes (0x28) */

/* 96517: RevealWindowForShowDesktop Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    uint32_t          wid;  /*  4 bytes (0x20..0x23) */
} OmniMIGRevealWindowForShowDesktopRequest;

/* 96518: GetContainerRect Request (Simple, Variable inline path) */
typedef struct {
    mach_msg_header_t head;          /* 24 bytes */
    NDR_record_t      ndr;           /*  8 bytes */
    char              path[1024];    /* inline path buffer */
} OmniMIGGetContainerRectRequest;

/* 96518: GetContainerRect Reply (Simple, 72 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    CGRect            rect;       /* 32 bytes (0x24..0x43): origin (x, y) + size (w, h) */
    uint32_t          flags;      /*  4 bytes (0x44..0x47) */
} OmniMIGGetContainerRectReply;

/* 96519: GetRectAndOrientation Client Registration Handshake (Complex, 1 Port, 56 Bytes)
 * Client registers notification Mach port right. Dock responds with a standard 36-byte
 * MIG handshake reply (OmniMIGSimpleReply, head 24B + ndr 8B + retCode 4B), then asynchronously
 * pushes dock geometry updates to the registered client port via Routine 97008 (76 Bytes).
 */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t client_port; /* 12 bytes: listener Mach receive/send right (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    uint64_t                   clientID;    /*  8 bytes: unique client token (0x30..0x37) */
} OmniMIGRegisterRectNotificationRequest;

/* 96519: GetRectAndOrientation Legacy Query Reply (Simple, 48 Bytes)
 * Provided for backward compatibility with legacy synchronous query patterns. Modern macOS
 * uses the 36-byte OmniMIGSimpleReply handshake followed by 97008 async notifications.
 */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;         /*  8 bytes (0x18..0x1F) */
    CGRect            rect;        /* 32 bytes (0x20..0x3F) */
    int32_t           orientation; /*  4 bytes (0x40..0x43): 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes (0x44..0x47): 1=start, 2=middle, 3=end */
    kern_return_t     retCode;     /*  4 bytes (0x48..0x4B) */
} OmniMIGGetRectReply;

/* 96519 / 97008 (0x17af0): Server Dock Geometry Async Push Notification (Simple, 76 Bytes)
 * Pushed asynchronously by Dock to the client port registered during the Routine 96519 handshake.
 */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes (0x00..0x17): msgh_id = 97008 (0x17af0) */
    NDR_record_t      ndr;         /*  8 bytes (0x18..0x1F) */
    CGRect            dockRect;    /* 32 bytes (0x20..0x3F): dock on-screen frame */
    int32_t           orientation; /*  4 bytes (0x40..0x43): 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes (0x44..0x47): 1=start, 2=middle, 3=end */
    uint32_t          flags;       /*  4 bytes (0x48..0x4B) */
} OmniMIGDockGeometryNotificationMsg;

typedef OmniMIGDockGeometryNotificationMsg OmniMIGDockRectNotificationMessage;

/* 96520: GetBooleanPreference Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
} OmniMIGGetBooleanPreferenceRequest;

/* 96520: GetBooleanPreference Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    boolean_t         val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetBooleanPreferenceReply;

/* 96521: SetBooleanPreference Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
    boolean_t         val;  /*  4 bytes (0x24..0x27) */
} OmniMIGSetBooleanPreferenceRequest;

/* 96522: GetFloatPreference Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
} OmniMIGGetFloatPreferenceRequest;

/* 96522: GetFloatPreference Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    float             val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetFloatPreferenceReply;

/* 96523: SetFloatPreference Request (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
    float             val;  /*  4 bytes (0x24..0x27) */
    uint32_t          aux;  /*  4 bytes (0x28..0x2B) */
} OmniMIGSetFloatPreferenceRequest;

/* 96524: GetEnumPreference Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
} OmniMIGGetEnumPreferenceRequest;

/* 96524: GetEnumPreference Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    int32_t           val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetEnumPreferenceReply;

/* 96525: SetEnumPreference Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    int32_t           key;  /*  4 bytes (0x20..0x23) */
    int32_t           val;  /*  4 bytes (0x24..0x27) */
} OmniMIGSetEnumPreferenceRequest;

/* 96526: GetOrientationPreference Request (Simple, 24 Bytes, Zero-In-Parameter, omit NDR) */
typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetOrientationPreferenceRequest;

/* 96526: GetOrientationPreference Reply (Simple, 48 Bytes) */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;         /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;     /*  4 bytes (0x20..0x23) */
    int32_t           orientation; /*  4 bytes (0x24..0x27): 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes (0x28..0x2B): 1=start, 2=middle, 3=end */
    uint32_t          aux;         /*  4 bytes (0x2C..0x2F) */
} OmniMIGGetOrientationPreferenceReply;

/* 96527: SetOrientationPreference Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;         /*  8 bytes (0x18..0x1F) */
    int32_t           orientation; /*  4 bytes (0x20..0x23) */
    int32_t           pinning;     /*  4 bytes (0x24..0x27) */
} OmniMIGSetOrientationPreferenceRequest;

/* 96528: GetWorkspacesKeyBindings Request (Simple, 24 Bytes, Zero-In-Parameter, omit NDR) */
typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesKeyBindingsRequest;

/* 96528: GetWorkspacesKeyBindings Reply (Simple, 56 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    uint32_t          slots[5];   /* 20 bytes (0x24..0x37): 5 keyboard shortcut values */
} OmniMIGGetWorkspacesKeyBindingsReply;

/* 96529: SetWorkspacesKeyBindings Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head;     /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;      /*  8 bytes (0x18..0x1F) */
    uint32_t          slots[2]; /*  8 bytes (0x20..0x27) */
} OmniMIGSetWorkspacesKeyBindingsRequest;

/* 96530: GetWorkspacesAppBindings Request (Simple, 24 Bytes, Zero-In-Parameter, omit NDR) */
typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesAppBindingsRequest;

/* 96530: GetWorkspacesAppBindings Reply (Simple, 72 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    uint32_t          slots[9];   /* 36 bytes (0x24..0x47) */
} OmniMIGGetWorkspacesAppBindingsReply; /* Total: exactly 72 bytes (0x48) */

/* 96531: SetWorkspacesAppBindings Request (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;     /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;      /*  8 bytes (0x18..0x1F) */
    uint32_t          slots[3]; /* 12 bytes (0x20..0x2B) */
} OmniMIGSetWorkspacesAppBindingsRequest;

/* 96533: GetWorkspacesCountPreference Request (Simple, 24 Bytes, Zero-In-Parameter, omit NDR) */
typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesCountRequest;

/* 96533: GetWorkspacesCountPreference Reply (Simple, 44 Bytes) */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    uint32_t          count;      /*  4 bytes (0x24..0x27): user space count */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetWorkspacesCountReply;

/* 96538: SendDragWindowMessage Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    uint32_t          wid;  /*  4 bytes (0x20..0x23) */
    float             x;    /*  4 bytes (0x24..0x27) */
} OmniMIGSendDragWindowMessageRequest;

/* 96539: SetProcessBitmap Request (Complex, 1 Port Descriptor, 80 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    OmniMIGProcessSerialNumber psn;         /*  8 bytes (0x30..0x37) */
    uint32_t                   contextId;   /*  4 bytes (0x38..0x3B) */
    uint8_t                    reserved[20];/* 20 bytes (0x3C..0x4F) */
} OmniMIGSetProcessBitmapRequest;

/* 96540: RemoveProcessBitmap Request (Simple, 40 Bytes) */
typedef struct {
    mach_msg_header_t          head; /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;  /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;  /*  8 bytes (0x20..0x27) */
} OmniMIGRemoveProcessBitmapRequest;

/* 96541: SetMinimizedWindowBitmap Request (Complex, 1 Port Descriptor, 72 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    uint32_t                   wid;         /*  4 bytes (0x30..0x33) */
    uint32_t                   contextId;   /*  4 bytes (0x34..0x37) */
    uint8_t                    reserved[16];/* 16 bytes (0x38..0x47) */
} OmniMIGSetMinimizedWindowBitmapRequest;

/* 96542: RemoveMinimizedWindowBitmap Request (Simple, 36 Bytes) */
typedef struct {
    mach_msg_header_t head; /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;  /*  8 bytes (0x18..0x1F) */
    uint32_t          wid;  /*  4 bytes (0x20..0x23) */
} OmniMIGRemoveMinimizedWindowBitmapRequest;

/* 96543: SetTrashWindowBitmap Request (Complex, 1 Port Descriptor, 68 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    uint32_t                   contextId;   /*  4 bytes (0x30..0x33) */
    uint8_t                    reserved[16];/* 16 bytes (0x34..0x43) */
} OmniMIGSetTrashWindowBitmapRequest;

/* 96544: SendNotification Request (Complex, 1 Port Descriptor, 60 Bytes) */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;        /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t port_desc;   /* 12 bytes (0x1C..0x27) */
    NDR_record_t               ndr;         /*  8 bytes (0x28..0x2F) */
    uint32_t                   opcode;      /*  4 bytes (0x30..0x33) */
    uint32_t                   data;        /*  4 bytes (0x34..0x37) */
    uint32_t                   reserved;    /*  4 bytes (0x38..0x3B) */
} OmniMIGSendNotificationRequest;

/* 96545: AddFileToDock Request (Complex, 1 OOL Descriptor, 60 Bytes) */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t path_desc;  /* 16 bytes: path buffer (0x1C..0x2B) */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    mach_msg_type_number_t    pathCnt;    /*  4 bytes (0x34..0x37) */
    int32_t                   section;    /*  4 bytes (0x38..0x3B) */
} OmniMIGAddFileToDockRequest;

/* 96546: _DSXSetMiniView Request (Simple, 52 Bytes)
 * Sets mini-view overlay window on Dock icon. Verified via live Dock.app disassembly (cmp w8, #52):
 * - head: 24 bytes (0x00..0x17)
 * - ndr:   8 bytes (0x18..0x1F)
 * - psn:   8 bytes (0x20..0x27)
 * - wid:   4 bytes (0x28..0x2B)
 * - contextId: 4 bytes (0x2C..0x2F)
 * - flags: 4 bytes (0x30..0x33)
 */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;       /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;       /*  8 bytes (0x20..0x27): Process Serial Number */
    uint32_t                   wid;       /*  4 bytes (0x28..0x2B): Window ID */
    uint32_t                   contextId; /*  4 bytes (0x2C..0x2F): CAContext ID */
    uint32_t                   flags;     /*  4 bytes (0x30..0x33): presentation flags */
} OmniMIGDSXSetMiniViewRequest;           /* Total: exactly 52 bytes (0x34) */

/* 96547: GetDesktopForDisplayAndSpace Request (Simple, Variable inline space UUID) */
typedef struct {
    mach_msg_header_t      head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t           ndr;            /*  8 bytes (0x18..0x1F) */
    uint32_t               display_id;     /*  4 bytes (0x20..0x23) */
    mach_msg_type_number_t spaceUUIDLen;   /*  4 bytes (0x24..0x27) */
    uint32_t               unused_pad;     /*  4 bytes (0x28..0x2B) */
    char                   spaceUUID[256]; /* 256 bytes (0x2C..) */
} OmniMIGGetDesktopRequest;

/* 96547: GetDesktopForDisplayAndSpace Reply (Complex, 1 OOL Descriptor, 56 Bytes) */
typedef struct {
    mach_msg_header_t         head;      /* 24 bytes (0x00..0x17): msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;      /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t path_desc; /* 16 bytes: address, flags, size (0x1C..0x2B) */
    NDR_record_t              ndr;       /*  8 bytes (0x2C..0x33) */
    mach_msg_type_number_t    pathCnt;   /*  4 bytes: byte count (0x34..0x37) */
} OmniMIGGetDesktopReply;

/* 96548: SetDesktopForDisplayAndSpace Request (Complex, 1 OOL Descriptor, Variable) */
typedef struct {
    mach_msg_header_t         head;           /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;           /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t path_desc;      /* 16 bytes: wallpaper path buffer (0x1C..0x2B) */
    NDR_record_t              ndr;            /*  8 bytes (0x2C..0x33) */
    uint32_t                  display_id;     /*  4 bytes (0x34..0x37) */
    mach_msg_type_number_t    spaceUUIDLen;   /*  4 bytes (0x38..0x3B) */
    char                      spaceUUID[128]; /* 128 bytes (0x3C..) */
} OmniMIGSetDesktopRequest;

/* 96549: SetProcessLabel Request (Complex, 1 OOL Descriptor, 116 Bytes) */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label buffer (0x1C..0x2B) */
    NDR_record_t               ndr;        /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes: target application PSN (0x34..0x3B) */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes: label byte count (0x3C..0x3F) */
    double                     coords[6];  /* 48 bytes (0x40..0x6F): layout anchor points */
    uint32_t                   badgeStyle; /*  4 bytes (0x70..0x73) */
} OmniMIGSetProcessLabelRequest;

/* 96550: SetWindowLabel Request (Complex, 1 OOL Descriptor, 120 Bytes) */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label buffer (0x1C..0x2B) */
    NDR_record_t               ndr;        /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes: application PSN (0x34..0x3B) */
    uint32_t                   wid;        /*  4 bytes: Window ID (0x3C..0x3F) */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes: label length (0x40..0x43) */
    double                     coords[6];  /* 48 bytes (0x44..0x73) */
    uint32_t                   badgeStyle; /*  4 bytes (0x74..0x77) */
} OmniMIGSetWindowLabelRequest;

/* 96551: Legacy Recents Routine Slot (Deprecated & NULL on macOS 15+ / macOS 27.2)
 * In live Dock.app mig_subsystem (subsystem 96500, offset 0x2c2698), slot 51 (msg_id 96551)
 * contains a NULL stub pointer (0x0) and returns MIG_BAD_ID (-303). OmniBlack strictly
 * enforces MIG_BAD_ID return and drains any incoming complex descriptors.
 */
#define DOCK_MSG_SET_PROCESS_RECENTS_DEPRECATED     96551

#pragma pack(pop)

#ifdef __cplusplus
}
#endif

#endif /* OMNI_BRIDGE_MACH_MIG_H */
