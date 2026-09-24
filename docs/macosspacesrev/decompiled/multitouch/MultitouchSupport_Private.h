//
// MultitouchSupport_Private.h
// Reverse Engineered C Header for Apple MultitouchSupport.framework
// Framework: /System/Library/PrivateFrameworks/MultitouchSupport.framework (macOS 27.2 arm64e)
// Subsystem: Trackpad Multitouch Contact Stream & HID Processing
//

#ifndef MultitouchSupport_Private_h
#define MultitouchSupport_Private_h

#include <stdint.h>
#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: - Forward Declarations & Device Types

typedef struct __MTDevice* MTDeviceRef;

// MARK: - Geometry Primitives

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    float x;
    float y;
} MTVector;

// MARK: - Contact State Enumeration

typedef enum {
    MTContactStateNotTouching = 1,
    MTContactStateStarting    = 2,
    MTContactStateHover       = 3,
    MTContactStateTouching    = 4,
    MTContactStateMoving      = 5,
    MTContactStateBreaking    = 6,
    MTContactStateLeaving     = 7
} MTContactState;

// MARK: - MTContact Structure Definition (Exact 96 Bytes)
// Stride: 96 bytes (0x60)
// Verified via ARM64 disassembly of MTContact_getCentroidPixel,
// MTContact_getEllipseMajorAxisRadius, MTContact_isActive, etc.

typedef struct {
    int32_t        frame;             // +0x00: Hardware frame counter
    int32_t        _pad0;             // +0x04: 32-bit alignment padding
    double         timestamp;         // +0x08: Hardware timestamp in monotonic seconds
    int32_t        identifier;        // +0x10: Stable finger tracking ID across frames
    int32_t        state;             // +0x14: MTContactState enum (1..7, 4=Touching, 5=Moving)
    int32_t        fingerId;          // +0x18: Sensor finger index
    int32_t        size;              // +0x1C: Contact sample / touch size count
    MTPoint        normalized;        // +0x20: Normalized coordinates [0.0, 1.0] (x at +0x20, y at +0x24)
    float          zDensity;          // +0x28: Capacitive touch area / density
    float          zForce;            // +0x2C: Sensor force reading
    float          activeFloat;       // +0x30: Active detection threshold (tested by MTContact_isActive)
    float          _pad1;             // +0x34: Reserved padding
    float          angle;             // +0x38: Ellipse orientation angle
    float          majorAxis;         // +0x3C: Ellipse major axis radius (tested by MTContact_getEllipseMajorAxisRadius)
    float          minorAxis;         // +0x40: Ellipse minor axis radius (tested by MTContact_getEllipseMinorAxisRadius)
    MTPoint        absolute;          // +0x44: Absolute sensor position (mm / sensor pixels)
    MTVector       velocity;          // +0x4C: Hardware-filtered velocity vector (vx at +0x4C, vy at +0x50)
    float          _reserved[2];      // +0x54: Additional hardware telemetry / SNR
} MTContact;                          // Total: 0x60 = 96 bytes

// MARK: - Callback Function Prototypes

/*!
 * @typedef MTContactCallbackFunction
 * @abstract Callback invoked per contact frame.
 */
typedef int (*MTContactCallbackFunction)(
    MTDeviceRef device,
    MTContact *contacts,
    int numContacts,
    double timestamp,
    int frame
);

/*!
 * @typedef MTContactCallbackFunctionWithRefcon
 * @abstract Context-carrying callback invoked per contact frame.
 */
typedef int (*MTContactCallbackFunctionWithRefcon)(
    MTDeviceRef device,
    MTContact *contacts,
    int numContacts,
    double timestamp,
    int frame,
    void *refcon
);

// MARK: - Device Lifecycle Functions

MTDeviceRef MTDeviceCreateDefault(void);
CFArrayRef  MTDeviceCreateList(void);
io_service_t MTDeviceGetService(MTDeviceRef device);
bool        MTDeviceIsRunning(MTDeviceRef device);
int         MTDeviceStart(MTDeviceRef device, int mode);
int         MTDeviceStop(MTDeviceRef device);

// MARK: - Callback Registration

void MTRegisterContactFrameCallback(
    MTDeviceRef device,
    MTContactCallbackFunction callback
);

void MTRegisterContactFrameCallbackWithRefcon(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);

void MTUnregisterContactFrameCallback(
    MTDeviceRef device,
    MTContactCallbackFunction callback
);

void MTUnregisterContactFrameCallbackWithRefcon(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);

// MARK: - Exported Contact Accessors & Utilities

void MTContact_getCentroidPixel(const MTContact *contact, float *outX, float *outY);
float MTContact_getEllipseMajorAxisRadius(const MTContact *contact);
float MTContact_getEllipseMinorAxisRadius(const MTContact *contact);
float MTContact_getEllipseMeanRadius(const MTContact *contact);
float MTContact_getEllipseEccentricity(const MTContact *contact);
bool  MTContact_isActive(const MTContact *contact);

double MTAbsoluteTimeGetCurrent(void);

#ifdef __cplusplus
}
#endif

#endif /* MultitouchSupport_Private_h */
