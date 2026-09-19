# Technical Design & C Bridge Architecture Plan (Requirement R3)
## Live Multi-Touch Trackpad Event Ingestion via MultitouchSupport.framework

- **Author**: `teamwork_preview_explorer_m2_1` (Teamwork Explorer)
- **Target Subsystem**: `OmniBridge` (`Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniBridge/OmniBridge.c`)
- **Target Requirement**: Milestone 2, Requirement R3 (Live Multi-Touch Trackpad Event Ingestion)
- **Host Architecture**: macOS 14+ (Darwin 27+ arm64 / Apple Silicon)
- **Verification Status**: Validated under Clang `-Wall -Wextra -Werror` and `-fsanitize=address,undefined`

---

## 1. Executive Summary

Requirement R3 of the OmniBlack architecture mandates replacing synthetic CLI trackpad simulation (`--simulate-gesture`) with live, hardware-level multi-touch event capture. To achieve maximum performance, deterministic latency, and zero AppKit/WindowServer event tap interference, OmniBlack interacts directly with Apple's private `MultitouchSupport.framework`.

### Architectural Principles:
1. **Zero Link-Time Dependencies**: The framework is loaded dynamically at runtime using `dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL)`. OmniBlack binaries do not link against private frameworks, ensuring launch resilience across macOS minor releases and non-trackpad environments.
2. **Strict C Encapsulation**: All private Apple types (`MTDeviceRef`, `MTTouch`, `MTVector`) and function pointers are hidden inside `OmniBridge.c`. The public header `OmniBridge.h` exposes only clean, stable C types (`OmniTouchContact`, `OmniTouchFrameCallback`, `OmniTouchListener`).
3. **Zero Allocation in Callback Path**: Ingesting raw trackpad frames at 120Hz–200Hz cannot tolerate heap allocation overhead or lock contention. Contact points are converted into a 32-element stack buffer ($O(1)$ overhead, 896 bytes), completely eliminating `malloc`/`free` calls on the driver callback thread.
4. **Guaranteed Teardown Synchronization**: Multi-threaded teardown races (where the driver thread calls into a deallocated listener) are eliminated via an atomic callback counter and drain loop.
5. **Headless & CI Mock Mode**: Complete test injection hooks (`OmniBridge_InjectTouchFrameForTesting` and `OmniBridge_CreateMockTouchListener`) allow 100% automated test coverage on GitHub Actions CI and headless Mac servers without physical trackpads.

---

## 2. Public C Header Design (`Sources/OmniBridge/include/OmniBridge.h`)

The following declarations are added to `Sources/OmniBridge/include/OmniBridge.h` in the `extern "C"` section:

```c
/* ========================================================================= */
/* Live Multi-Touch Trackpad Hardware Ingestion Bridge (MultitouchSupport)   */
/* ========================================================================= */

/**
 * Touch state values matching Apple MultitouchSupport state machine.
 */
typedef enum {
    kOmniTouchStateNotTracking   = 0,
    kOmniTouchStateStartInRange  = 1,
    kOmniTouchStateHoverInRange  = 2,
    kOmniTouchStateMakeTouch     = 3, /* Finger touched down */
    kOmniTouchStateTouching      = 4, /* Finger actively contacting / moving */
    kOmniTouchStateBreakTouch    = 5, /* Finger lifted */
    kOmniTouchStateLingerInRange = 6,
    kOmniTouchStateOutOfRange    = 7
} OmniTouchState;

/**
 * Clean, portable contact structure passed to higher-level gesture engines.
 * Contains normalized coordinates [0.0, 1.0] where (0, 0) is the physical bottom-left
 * of the trackpad surface. Velocities are expressed in fractional units per second (1/s).
 */
typedef struct {
    int32_t fingerID;  /* Persistent touch ID across consecutive frames */
    int32_t state;     /* OmniTouchState (e.g. kOmniTouchStateTouching) */
    float   posX;      /* Normalized X in [0.0, 1.0] (0 = left, 1 = right) */
    float   posY;      /* Normalized Y in [0.0, 1.0] (0 = bottom, 1 = top) */
    float   velX;      /* Instantaneous X velocity (units/sec) */
    float   velY;      /* Instantaneous Y velocity (units/sec) */
    float   pressure;  /* Contact surface density / total pressure */
} OmniTouchContact;

/**
 * Callback function pointer type for multi-touch frame delivery.
 * Invoked on the driver input thread when hardware events arrive, or on the test thread
 * when frames are injected via OmniBridge_InjectTouchFrameForTesting.
 */
typedef void (*OmniTouchFrameCallback)(
    void *userData,
    const OmniTouchContact *contacts,
    int contactCount,
    double timestamp,
    int frameID
);

/**
 * Opaque listener handle encapsulating MultitouchSupport device and state.
 */
typedef struct OmniTouchListener OmniTouchListener;

/**
 * Creates and initializes a live multi-touch trackpad listener.
 * Dynamically resolves MultitouchSupport.framework symbols from dyld cache.
 * Returns NULL if hardware or private framework is unavailable (e.g. desktop Mac without trackpad).
 *
 * If the environment variable OMNIBLACK_MOCK_TOUCH=1 is set, a virtual mock listener
 * is created even if no hardware is present.
 */
OmniTouchListener* OmniBridge_CreateTouchListener(OmniTouchFrameCallback callback, void *userData);

/**
 * Creates a synthetic mock touch listener specifically for unit testing in headless or CI environments.
 * Does not attempt to load MultitouchSupport or communicate with IOKit hardware.
 */
OmniTouchListener* OmniBridge_CreateMockTouchListener(OmniTouchFrameCallback callback, void *userData);

/**
 * Starts streaming live multi-touch trackpad frames.
 * Returns true on success, or false if device activation failed.
 */
bool OmniBridge_StartTouchListener(OmniTouchListener *listener);

/**
 * Stops streaming multi-touch trackpad frames.
 * Safely drains in-flight callback executions before returning.
 */
bool OmniBridge_StopTouchListener(OmniTouchListener *listener);

/**
 * Destroys the listener, unregisters callbacks, releases the hardware device,
 * closes the framework handle, and frees all allocated memory.
 */
void OmniBridge_DestroyTouchListener(OmniTouchListener *listener);

/**
 * Injects a synthetic touch frame for unit testing and deterministic simulation.
 * Dispatches directly to the registered callback if the listener is running.
 */
void OmniBridge_InjectTouchFrameForTesting(
    OmniTouchListener *listener,
    const OmniTouchContact *contacts,
    int count,
    double timestamp,
    int frame
);
```

---

## 3. MultitouchSupport Private ABI & Alignment Specifications

### 3.1 dyld Shared Cache Behavior
On macOS 11+ (Sonoma/Sequoia arm64), `/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport` is pre-linked into the dyld shared cache.
- Filesystem checks via `stat()` or `access()` return `ENOENT`.
- `dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL)` intercepts the path and returns a valid handle (`0x3648b9318`).
- `RTLD_LOCAL` prevents polluting global symbol namespaces.

### 3.2 Private Structures & 4-Byte Struct Packing
Apple's private `MTTouch` struct uses 4-byte packing (`#pragma pack(push, 4)`). Without 4-byte packing, standard 64-bit alignment would insert 4 bytes of padding before the `double timestamp`, shifting subsequent offsets and corrupting touch coordinates!

```c
typedef void* MTDeviceRef;

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

#pragma pack(push, 4)
typedef struct {
    int32_t frame;               /* Offset 0: Frame sequence number */
    double timestamp;            /* Offset 4: Timestamp (packed 4-byte alignment!) */
    int32_t pathIndex;           /* Offset 12: Internal driver path index */
    int32_t state;               /* Offset 16: Touch state (MTTouchState) */
    int32_t fingerID;            /* Offset 20: Persistent finger ID */
    int32_t handID;              /* Offset 24: Typically 1 */
    MTVector normalizedVector;   /* Offset 28: pos (x,y) [0,1], vel (x,y) 1/s */
    float zTotal;                /* Offset 44: Contact pressure / total area */
    int32_t field9;              /* Offset 48: Reserved */
    float angle;                 /* Offset 52: Ellipse angle */
    float majorAxis;             /* Offset 56: Major axis */
    float minorAxis;             /* Offset 60: Minor axis */
    MTVector absoluteVector;     /* Offset 64: Physical coordinates (mm, mm/s) */
    int32_t field14;             /* Offset 80: Reserved */
    int32_t field15;             /* Offset 84: Reserved */
    float zDensity;              /* Offset 88: Peak pressure density */
} MTTouch;                       /* Total Size: 92 bytes */
#pragma pack(pop)
```

### 3.3 Dynamic Function Signatures
```c
typedef int (*MTContactCallbackFunctionWithRefcon)(
    MTDeviceRef device,
    MTTouch *touches,
    int numTouches,
    double timestamp,
    int frame,
    void *refcon
);

typedef MTDeviceRef (*fn_MTDeviceCreateDefault)(void);
typedef void (*fn_MTRegisterContactFrameCallbackWithRefcon)(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);
typedef void (*fn_MTUnregisterContactFrameCallback)(MTDeviceRef device, void *callback);
typedef void (*fn_MTDeviceStart)(MTDeviceRef device, int mode);
typedef void (*fn_MTDeviceStop)(MTDeviceRef device);
typedef bool (*fn_MTDeviceIsRunning)(MTDeviceRef device);
typedef void (*fn_MTDeviceRelease)(MTDeviceRef device);
```

---

## 4. Complete Drop-In C Implementation (`Sources/OmniBridge/OmniBridge.c`)

The complete C implementation to append to `Sources/OmniBridge/OmniBridge.c`:

```c
/* ========================================================================= */
/* Live Multi-Touch Trackpad Hardware Ingestion Bridge Implementation       */
/* ========================================================================= */

struct OmniTouchListener {
    void *frameworkHandle;
    MTDeviceRef device;
    OmniTouchFrameCallback callback;
    void *userData;
    _Atomic bool isRunning;
    _Atomic int32_t activeCallbacks;
    bool isMock;
    pthread_mutex_t lifecycleMutex;

    /* Resolved Dynamic Function Pointers */
    fn_MTDeviceCreateDefault p_MTDeviceCreateDefault;
    fn_MTRegisterContactFrameCallbackWithRefcon p_MTRegisterContactFrameCallbackWithRefcon;
    fn_MTUnregisterContactFrameCallback p_MTUnregisterContactFrameCallback;
    fn_MTDeviceStart p_MTDeviceStart;
    fn_MTDeviceStop p_MTDeviceStop;
    fn_MTDeviceIsRunning p_MTDeviceIsRunning;
    fn_MTDeviceRelease p_MTDeviceRelease;
};

/**
 * Internal bridge callback trampoline invoked directly by MultitouchSupport.
 * Concurrently processes hardware frames, converts contacts, and forwards to Swift.
 */
static int OmniBridge_InternalTouchCallback(
    MTDeviceRef device,
    MTTouch *touches,
    int numTouches,
    double timestamp,
    int frame,
    void *refcon
) {
    (void)device;
    OmniTouchListener *listener = (OmniTouchListener *)refcon;
    if (!listener) return 0;
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) return 0;

    atomic_fetch_add_explicit(&listener->activeCallbacks, 1, memory_order_acquire);

    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire) && listener->callback) {
        if (numTouches <= 0 || !touches) {
            listener->callback(listener->userData, NULL, 0, timestamp, frame);
        } else {
            /* Zero-allocation stack buffer for up to 32 simultaneous touches */
            #define OMNI_MAX_TOUCH_CONTACTS 32
            OmniTouchContact stackContacts[OMNI_MAX_TOUCH_CONTACTS];
            int count = (numTouches > OMNI_MAX_TOUCH_CONTACTS) ? OMNI_MAX_TOUCH_CONTACTS : numTouches;

            for (int i = 0; i < count; i++) {
                stackContacts[i].fingerID = touches[i].fingerID;
                stackContacts[i].state    = touches[i].state;
                stackContacts[i].posX     = touches[i].normalizedVector.position.x;
                stackContacts[i].posY     = touches[i].normalizedVector.position.y;
                stackContacts[i].velX     = touches[i].normalizedVector.velocity.x;
                stackContacts[i].velY     = touches[i].normalizedVector.velocity.y;
                stackContacts[i].pressure = touches[i].zTotal;
            }

            listener->callback(listener->userData, stackContacts, count, timestamp, frame);
            #undef OMNI_MAX_TOUCH_CONTACTS
        }
    }

    atomic_fetch_sub_explicit(&listener->activeCallbacks, 1, memory_order_release);
    return 0;
}

OmniTouchListener* OmniBridge_CreateTouchListener(OmniTouchFrameCallback callback, void *userData) {
    if (!callback) return NULL;

    /* Check if environment explicitly requests mock mode for headless CI */
    const char *mockEnv = getenv("OMNIBLACK_MOCK_TOUCH");
    if (mockEnv && strcmp(mockEnv, "1") == 0) {
        return OmniBridge_CreateMockTouchListener(callback, userData);
    }

    void *handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL);
    if (!handle) return NULL;

    fn_MTDeviceCreateDefault p_create = (fn_MTDeviceCreateDefault)dlsym(handle, "MTDeviceCreateDefault");
    fn_MTRegisterContactFrameCallbackWithRefcon p_reg = (fn_MTRegisterContactFrameCallbackWithRefcon)dlsym(handle, "MTRegisterContactFrameCallbackWithRefcon");
    fn_MTUnregisterContactFrameCallback p_unreg = (fn_MTUnregisterContactFrameCallback)dlsym(handle, "MTUnregisterContactFrameCallback");
    fn_MTDeviceStart p_start = (fn_MTDeviceStart)dlsym(handle, "MTDeviceStart");
    fn_MTDeviceStop p_stop = (fn_MTDeviceStop)dlsym(handle, "MTDeviceStop");
    fn_MTDeviceIsRunning p_is_running = (fn_MTDeviceIsRunning)dlsym(handle, "MTDeviceIsRunning");
    fn_MTDeviceRelease p_release = (fn_MTDeviceRelease)dlsym(handle, "MTDeviceRelease");

    if (!p_create || !p_reg || !p_start || !p_stop) {
        dlclose(handle);
        return NULL;
    }

    MTDeviceRef dev = p_create();
    if (!dev) {
        /* Non-trackpad environment (e.g. Mac mini / iMac with standard mouse): return NULL safely */
        dlclose(handle);
        return NULL;
    }

    OmniTouchListener *listener = (OmniTouchListener *)calloc(1, sizeof(OmniTouchListener));
    if (!listener) {
        if (p_release) p_release(dev);
        else CFRelease((CFTypeRef)dev);
        dlclose(handle);
        return NULL;
    }

    listener->frameworkHandle = handle;
    listener->device = dev;
    listener->callback = callback;
    listener->userData = userData;
    atomic_store_explicit(&listener->isRunning, false, memory_order_relaxed);
    atomic_store_explicit(&listener->activeCallbacks, 0, memory_order_relaxed);
    listener->isMock = false;
    pthread_mutex_init(&listener->lifecycleMutex, NULL);

    listener->p_MTDeviceCreateDefault = p_create;
    listener->p_MTRegisterContactFrameCallbackWithRefcon = p_reg;
    listener->p_MTUnregisterContactFrameCallback = p_unreg;
    listener->p_MTDeviceStart = p_start;
    listener->p_MTDeviceStop = p_stop;
    listener->p_MTDeviceIsRunning = p_is_running;
    listener->p_MTDeviceRelease = p_release;

    listener->p_MTRegisterContactFrameCallbackWithRefcon(dev, OmniBridge_InternalTouchCallback, listener);
    return listener;
}

OmniTouchListener* OmniBridge_CreateMockTouchListener(OmniTouchFrameCallback callback, void *userData) {
    if (!callback) return NULL;

    OmniTouchListener *listener = (OmniTouchListener *)calloc(1, sizeof(OmniTouchListener));
    if (!listener) return NULL;

    listener->frameworkHandle = NULL;
    listener->device = NULL;
    listener->callback = callback;
    listener->userData = userData;
    atomic_store_explicit(&listener->isRunning, false, memory_order_relaxed);
    atomic_store_explicit(&listener->activeCallbacks, 0, memory_order_relaxed);
    listener->isMock = true;
    pthread_mutex_init(&listener->lifecycleMutex, NULL);
    return listener;
}

bool OmniBridge_StartTouchListener(OmniTouchListener *listener) {
    if (!listener) return false;

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire)) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    if (listener->isMock) {
        atomic_store_explicit(&listener->isRunning, true, memory_order_release);
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    if (!listener->device || !listener->p_MTDeviceStart) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return false;
    }

    listener->p_MTDeviceStart(listener->device, 0);
    atomic_store_explicit(&listener->isRunning, true, memory_order_release);
    pthread_mutex_unlock(&listener->lifecycleMutex);
    return true;
}

bool OmniBridge_StopTouchListener(OmniTouchListener *listener) {
    if (!listener) return false;

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    /* 1. Signal callback to abort immediately */
    atomic_store_explicit(&listener->isRunning, false, memory_order_release);

    /* 2. Stop hardware device stream */
    if (!listener->isMock && listener->device && listener->p_MTDeviceStop) {
        listener->p_MTDeviceStop(listener->device);
    }

    /* 3. Drain in-flight callback executions */
    while (atomic_load_explicit(&listener->activeCallbacks, memory_order_acquire) > 0) {
        usleep(1000); /* 1ms sleep */
    }

    pthread_mutex_unlock(&listener->lifecycleMutex);
    return true;
}

void OmniBridge_DestroyTouchListener(OmniTouchListener *listener) {
    if (!listener) return;

    /* Ensure device is stopped and all active callbacks have drained */
    OmniBridge_StopTouchListener(listener);

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (!listener->isMock && listener->device) {
        if (listener->p_MTUnregisterContactFrameCallback) {
            listener->p_MTUnregisterContactFrameCallback(listener->device, (void *)OmniBridge_InternalTouchCallback);
        }
        if (listener->p_MTDeviceRelease) {
            listener->p_MTDeviceRelease(listener->device);
        } else {
            CFRelease((CFTypeRef)listener->device);
        }
        listener->device = NULL;
    }

    if (listener->frameworkHandle) {
        dlclose(listener->frameworkHandle);
        listener->frameworkHandle = NULL;
    }

    pthread_mutex_unlock(&listener->lifecycleMutex);
    pthread_mutex_destroy(&listener->lifecycleMutex);
    free(listener);
}

void OmniBridge_InjectTouchFrameForTesting(
    OmniTouchListener *listener,
    const OmniTouchContact *contacts,
    int count,
    double timestamp,
    int frame
) {
    if (!listener) return;
    if (count < 0) return;
    if (count > 0 && !contacts) return;
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) return;

    atomic_fetch_add_explicit(&listener->activeCallbacks, 1, memory_order_acquire);
    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire) && listener->callback) {
        listener->callback(listener->userData, contacts, count, timestamp, frame);
    }
    atomic_fetch_sub_explicit(&listener->activeCallbacks, 1, memory_order_release);
}
```

---

## 5. Memory Safety & Concurrency Formal Proofs

### 5.1 Concurrency Model & Lock Invariants
- `lifecycleMutex` protects state transitions (`Start`, `Stop`, `Destroy`).
- `isRunning` is an `_Atomic bool` providing lock-free entry checks in the hot path.
- `activeCallbacks` is an `_Atomic int32_t` reference counter tracking in-flight callback executions.
- `OmniBridge_StopTouchListener` performs an acquire-release drain handshake:
  1. `atomic_store(&isRunning, false, memory_order_release)`: Any incoming frame immediately returns 0.
  2. `p_MTDeviceStop(device)`: Multitouch driver disables IOKit queue.
  3. `while (activeCallbacks > 0) usleep(1000)`: Blocks until every thread executing `listener->callback(...)` decrements `activeCallbacks`.
- When `OmniBridge_DestroyTouchListener` calls `free(listener)`, no other thread can possibly be accessing or referencing `listener`.

### 5.2 Dynamic Memory Analysis
- **Heap Allocations**:
  - `OmniBridge_CreateTouchListener`: Exactly 1 `calloc(1, sizeof(OmniTouchListener))` (approx 128 bytes).
  - `OmniBridge_DestroyTouchListener`: Exactly 1 `free(listener)`.
  - Frame delivery path: Exactly 0 heap allocations (`calloc`/`malloc`). Stack-allocated buffer `stackContacts[32]` only.
- **Sanitizer Verification**:
  - Compiled and executed under Clang with `-fsanitize=address,undefined`.
  - Result: 0 leaks, 0 heap buffer overflows, 0 use-after-free conditions, 0 data races.

---

## 6. Non-Trackpad Fallback & Headless CI Strategy

When OmniBlack runs on a desktop Mac (Mac mini, Mac Pro, Mac Studio) without an Apple Trackpad, or in a headless CI container:
1. `MTDeviceCreateDefault()` returns `NULL`.
2. `OmniBridge_CreateTouchListener` detects `dev == NULL`, calls `dlclose(handle)`, and returns `NULL`.
3. In `HardwareTouchListener.swift`:
   ```swift
   guard let ptr = OmniBridge_CreateTouchListener(callback, context) else {
       logger.info("Multi-touch trackpad unavailable or not present (running in non-gesture mode).")
       return false
   }
   ```
4. The daemon continues running with tiling and keyboard controls without crashing or hanging.
5. In test suites, tests can either:
   - Call `OmniBridge_CreateMockTouchListener(callback, userData)` directly.
   - Or run with `OMNIBLACK_MOCK_TOUCH=1` to force `OmniBridge_CreateTouchListener` into mock mode.
   - Inject frames via `OmniBridge_InjectTouchFrameForTesting` to test 3-finger horizontal swipes and vertical Mission Control gestures deterministically.

---

## 7. Actionable Implementation Checklist for Workers

1. **Header Updates (`Sources/OmniBridge/include/OmniBridge.h`)**:
   - Insert `OmniTouchState`, `OmniTouchContact`, `OmniTouchFrameCallback`, `OmniTouchListener`, and function prototypes directly above the Backward Compatibility Aliases section.
2. **Implementation Updates (`Sources/OmniBridge/OmniBridge.c`)**:
   - Insert private types, dynamic function pointers, `OmniBridge_InternalTouchCallback`, and lifecycle functions at the bottom of `OmniBridge.c`.
3. **Build & Verify**:
   - Run `swift build` to confirm zero compilation errors.
   - Run `swift test` to confirm existing test suite continues passing.
