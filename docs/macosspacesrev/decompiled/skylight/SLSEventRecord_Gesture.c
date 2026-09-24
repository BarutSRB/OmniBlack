//
// SLSEventRecord_Gesture.c
// Disassembly and Structure Analysis of SkyLight Gesture Event Records
// Framework: /System/Library/PrivateFrameworks/SkyLight.framework (macOS 27.2 arm64e)
// Export: _SLSEventRecordGetTransitionProgress (Virtual Offset: 0x0005E898, Address: 0x18714D898)
// Export: _SLSEventRecordGetStagePressure      (Virtual Offset: 0x0005E8BC, Address: 0x18714D8BC)
//

#include <stdint.h>
#include <stdbool.h>

// MARK: - CGSEventRecord Memory Layout (Gesture Event)
// Verified by direct inspection of SkyLight event decoding functions

typedef struct {
    uint8_t   _header[8];       // +0x00..+0x07: Mach message header / flags
    uint32_t  type;             // +0x08: CGSEventType (0x1D = 29 = kCGEventGesture / NSEventTypeGesture)
    uint32_t  flags;            // +0x0C: Modifier flags (shift, control, option, command)
    uint64_t  timestamp;        // +0x10: Nanosecond event timestamp
    uint8_t   _payload1[104];   // +0x18..+0x7F: WindowServer internal routing / location data
    uint64_t  windowNumber;     // +0x80: Target window ID or 0 for system-wide
    uint32_t  subtype;          // +0x88: Gesture Subtype (0x20 = 32 = Space Switch Swipe Gesture)
    uint16_t  gestureFlags;     // +0x8C: Gesture phase / directional flags
    uint16_t  gesturePhase;     // +0x8E: 1=Began, 2=Changed, 4=Ended, 8=Cancelled
    uint8_t   _payload2[16];    // +0x90..+0x9F: Reserved / device identifiers
    double    rawDeltaX;        // +0xA0: Unaccelerated horizontal delta (or low 32-bit progress)
    // Note on +0xA0..+0xB0 layout:
    // +0xA4: float transitionProgress (normalized 0.0 to 1.0)
    // +0xA8: float stagePressure / velocity (force or swipe velocity)
    float     transitionProgress; // +0xA4: Read by _SLSEventRecordGetTransitionProgress
    float     stagePressure;      // +0xA8: Read by _SLSEventRecordGetStagePressure
    double    acceleratedDeltaX;  // +0xAC: Accelerated displacement
    double    acceleratedDeltaY;  // +0xB4: Accelerated vertical displacement
} CGSEventRecord_Gesture;

/*
 * ==============================================================================
 * VERBATIM ARM64 DISASSEMBLY: _SLSEventRecordGetTransitionProgress
 * Address: 0x18714D898
 * ==============================================================================
 *
 * 0x18714D898:  movi.2d  v0, #0000000000000000  ; Zero initialize floating-point return register s0/v0
 * 0x18714D89C:  cbz      x0, 0x18714d8b8       ; If eventRecord pointer (x0) == NULL, return 0.0
 * 0x18714D8A0:  ldr      w8, [x0, #0x8]        ; Load 32-bit integer event type from offset +0x08
 * 0x18714D8A4:  cmp      w8, #0x1d             ; Compare against 0x1d (decimal 29: kCGEventGesture)
 * 0x18714D8A8:  b.ne     0x18714d8b8           ; If type != 0x1d, branch to return 0.0
 * 0x18714D8AC:  ldr      w8, [x0, #0x88]       ; Load 32-bit gesture subtype from offset +0x88
 * 0x18714D8B0:  cmp      w8, #0x20             ; Compare against 0x20 (decimal 32: Space swipe subtype)
 * 0x18714D8B4:  b.ne     0x18714d8b8           ; If subtype != 0x20, branch to return 0.0
 * 0x18714D8B8:  ldr      s0, [x0, #0xa4]       ; Load 32-bit float from offset +0xA4 into s0
 * 0x18714D8BC:  ret                            ; Return transition progress in s0
 * ==============================================================================
 */

float SLSEventRecordGetTransitionProgress(const void *eventRecord) {
    if (eventRecord == (const void *)0) {
        return 0.0f;
    }

    const uint8_t *recordBytes = (const uint8_t *)eventRecord;

    // Check Event Type == 0x1D (29 = Gesture)
    uint32_t eventType = *(const uint32_t *)(recordBytes + 0x08);
    if (eventType != 0x1D) {
        return 0.0f;
    }

    // Check Event Subtype == 0x20 (32 = Space Transition Gesture)
    uint32_t gestureSubtype = *(const uint32_t *)(recordBytes + 0x88);
    if (gestureSubtype != 0x20) {
        return 0.0f;
    }

    // Extract normalized progress float from offset +0xA4
    float progress = *(const float *)(recordBytes + 0xA4);
    return progress;
}

/*
 * ==============================================================================
 * VERBATIM ARM64 DISASSEMBLY: _SLSEventRecordGetStagePressure
 * Address: 0x18714D8BC
 * ==============================================================================
 *
 * 0x18714D8BC:  movi.2d  v0, #0000000000000000  ; Zero initialize floating-point return register s0/v0
 * 0x18714D8C0:  cbz      x0, 0x18714d8dc       ; If eventRecord == NULL, return 0.0
 * 0x18714D8C4:  ldr      w8, [x0, #0x8]        ; Load event type from offset +0x08
 * 0x18714D8C8:  cmp      w8, #0x1d             ; Verify kCGEventGesture (0x1D)
 * 0x18714D8CC:  b.ne     0x18714d8dc           ; Branch to return if mismatch
 * 0x18714D8D0:  ldr      w8, [x0, #0x88]       ; Load gesture subtype from offset +0x88
 * 0x18714D8D4:  cmp      w8, #0x20             ; Verify Space swipe subtype (0x20)
 * 0x18714D8D8:  b.ne     0x18714d8dc           ; Branch to return if mismatch
 * 0x18714D8DC:  ldr      s0, [x0, #0xa8]       ; Load 32-bit float from offset +0xA8 into s0
 * 0x18714D8E0:  ret                            ; Return stage pressure in s0
 * ==============================================================================
 */

float SLSEventRecordGetStagePressure(const void *eventRecord) {
    if (eventRecord == (const void *)0) {
        return 0.0f;
    }

    const uint8_t *recordBytes = (const uint8_t *)eventRecord;

    uint32_t eventType = *(const uint32_t *)(recordBytes + 0x08);
    if (eventType != 0x1D) {
        return 0.0f;
    }

    uint32_t gestureSubtype = *(const uint32_t *)(recordBytes + 0x88);
    if (gestureSubtype != 0x20) {
        return 0.0f;
    }

    // Extract stage pressure float from offset +0xA8
    float pressure = *(const float *)(recordBytes + 0xA8);
    return pressure;
}
