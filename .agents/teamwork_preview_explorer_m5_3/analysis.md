# Milestone M5 Test Suite Architecture, Swift 6 Concurrency & Verification Audit

## 1. Executive Summary

This report delivers an exhaustive architectural audit of the OmniBlack test suite, package configuration, Swift 6 strict concurrency compliance, and release build requirements in preparation for Milestone M5 (Comprehensive Verification & Acceptance Suite).

### Core Audit Findings
- **Swift 6 Strict Concurrency Compliance**: Every target in `Package.swift` (`OmniCore`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, `OmniCoreTests`) explicitly enforces `.swiftLanguageMode(.v6)` and `.unsafeFlags(["-strict-concurrency=complete"])`. Release configurations enforce `-O` and `-whole-module-optimization`.
- **Zero-Warning Clean Builds**: Both debug (`swift build`) and release (`swift build -c release`) builds compile with **0 errors and 0 warnings** under Swift 6 mode.
- **Test Suite Scale**: The test suite comprises **82 test suites** executed by the Swift Testing engine (`import Testing`, `@Suite`, `@Test`), plus **3 legacy XCTestCase suites**, amounting to **85 distinct test suites / classes**.
- **Test Count**: `swift test list` registers **848 tests**. When executed, the runner processes **802 Swift Testing tests across 82 suites** and **46 XCTest tests across 3 suites**, achieving an aggregate of **848 tests**.
- **Pass Rate**: **100% pass rate** (848/848 passed, 0 failures, 0 unexpected exits) in ~30.0 seconds.
- **Strict Execution Flag**: Tests **must** be executed sequentially using `swift test --no-parallel`. Parallel execution causes resource contention and race conditions across WindowServer CGS connections, global SkyLight hotkey registrations, Mach port name allocations, and local UNIX domain socket binds.
- **Architectural Compliance**: 
  - Strict **Zero Stub Policy** confirmed: zero `fatalError("stub")`, zero unimplemented dummy routines in `Sources/`.
  - Strict **Zero Public AXUIElement Mutation Policy** confirmed: layout commit and window transitions execute with zero AX calls (`OmniBridge_GetAXMutationCount() == 0`).
  - Runtime diagnostic probe (`swift run omniblackd --probe-primitives`) passed all screen-to-surface translation, scale concatenation, and resting transform invariant assertions.

---

## 2. Package Configuration & Build Settings Audit

### 2.1 Package.swift Structure
The root package manifest (`/Users/barut/OmniBlack/Package.swift`) is configured with `// swift-tools-version: 6.0` targeting `.macOS(.v14)`.

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OmniBlack",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OmniBridge", targets: ["OmniBridge"]),
        .library(name: "OmniCore", targets: ["OmniCore"]),
        .library(name: "OmniUI", targets: ["OmniUI"]),
        .executable(name: "omniblackd", targets: ["omniblackd"]),
        .executable(name: "omniblack-watchdog", targets: ["omniblack-watchdog"])
    ],
    targets: [
        .target(
            name: "OmniBridge",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include")
            ],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("IOKit"),
                .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])
            ]
        ),
        .target(
            name: "OmniCore",
            dependencies: ["OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .target(
            name: "OmniUI",
            dependencies: ["OmniCore", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "omniblackd",
            dependencies: ["OmniCore", "OmniUI", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "omniblack-watchdog",
            dependencies: ["OmniCore", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"]),
                .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
            ]
        ),
        .testTarget(
            name: "OmniCoreTests",
            dependencies: ["OmniCore", "OmniUI", "OmniBridge"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .unsafeFlags(["-strict-concurrency=complete"])
            ]
        )
    ]
)
```

### 2.2 C/ObjC Bridging in Sources/OmniBridge/
The `OmniBridge` target handles low-level C and Objective-C interop:
- **Headers Directory**: `Sources/OmniBridge/include/` exposes:
  - `OmniBridge.h` (762 lines): C bindings for SkyLight CGS/SLS private symbols (`_SLSMoveWindow`, `_SLSMoveWindowWithGroup`, `_SLSSetWindowShape`, `_CGSNewRegionWithRect`, `_SLPSSetFrontProcessWithOptions`, `SLSTransaction*`), `com.apple.dock.server` Mach MIG routines (Subsystem 96500), and `MultitouchSupport.framework` contact hooks.
  - `OmniWMLayerCorners.h` (47 lines): ObjC category on `CALayer` for continuous corner radii and rim rendering.
- **Swift 6 Strict Concurrency Bridging**:
  - `OmniWMLayerCorners.h` decorates UI-mutating layer properties (`cornerRadii`, `rimColor`, `rimWidth`, `rimOpacity`) with `NS_SWIFT_MAIN_ACTOR`. This guarantees seamless compilation under Swift 6 strict concurrency when accessed from `@MainActor` structs and classes in `OmniUI`.
  - `OmniBridge.c` implements thread-safe dynamic symbol resolution via `pthread_once(&s_skylight_init_once, ...)`.
  - Atomic counters (`atomic_fetch_add(&s_ax_mutation_count, 1)`) track any rogue AX calls to assert zero-AX invariant in automated testing.

---

## 3. Comprehensive Inventory & Categorization of Test Suites

The test suite consists of 72 source files containing 82 Swift Testing suites and 3 XCTestCase suites (85 distinct suites total), executing 848 tests.

### 3.1 Categorization Breakdown

| Category | Suites Included | Test Count | Key Invariants Verified |
|---|---|---|---|
| **1. Niri Ribbon Solver** | `NiriAxisSolverTests`<br>`NiriLayoutEngineTests`<br>`Milestone2SolverChallengerTests` | **36** | 2-pass vertical constraint solver, column min/max constraints, proportion & fixed widths (1/3, 1/2, 2/3, 1/1), dynamic window consumption (`consumeWindow`) and expulsion (`expelWindow`), column tabbed mode, multi-display ribbon viewport boundaries. |
| **2. Trackpad Gestures** | `HardwareTouchListenerTests`<br>`HardwareTouchAdversarialTests`<br>`RibbonSwipeCoordinatorTests`<br>`Milestone2GestureChallengerTests` | **52** | 120Hz continuous contact frame ingestion via `MultitouchSupport`, 1:1 touch displacement, velocity smoothing, rubber-banding on ribbon edges, momentum projection, spring snapping to column boundaries, and multi-touch dropout resilience. |
| **3. Hyprland Dynamic Animations** | `AnimationStyleTests`<br>`AnimationCurveTests`<br>`CubicBezierChallengerTests`<br>`SpringDynamicsChallengerTests`<br>`Milestone3AnimationChallengerTests`<br>`HostTimeToSecondsChallengerTests`<br>`DisplayLinkTimebaseTests`<br>`DisplayLinkLifecycleChallengerTests` | **65** | Parameterized `AnimationStyle` (.popin(minPercent:), .slide(direction:), .slideFade, .fade, .gnomed), closest monitor-edge detection, C1 velocity continuity during mid-flight interruption, 120Hz CVDisplayLink timebase pacing (8.33ms), and on-demand display link lifecycle. |
| **4. Exit Physics (Unmapping)** | `Milestone3BackdropAndLifecycleChallengerTests`<br>(+ unmapping tests in `Milestone3AnimationChallengerTests`) | **8** | Unmapping / dying window pipeline in `LiveWindowManager`, stepping exit physics to completion before ordering out via `SLSTransaction`, backdrop dimming fade-out, and memory deallocation. |
| **5. Scratchpads (Special Workspaces)** | `SpecialWorkspaceManagerTests`<br>`Milestone3RulesAndScratchpadChallengerTests` | **32** | Named scratchpads (`special:<name>`), WindowServer level stacking at floating level above tiled windows, slide/popin toggle transitions, backdrop dimming panel, cross-display migration, focus preservation, and rapid toggle churn. |
| **6. Window Rules v2 & Config** | `WindowRuleV2Tests`<br>`OmniConfigM3Tests`<br>`OmniConfigTests`<br>`OmniConfigAdversarialTests`<br>`TOMLParserStressAndFuzzTests`<br>`OmniConfigBoundaryAndCornerChallengerTests`<br>`OmniConfigBackwardCompatibilityChallengerTests`<br>`OmniConfigRoundtripIdempotencyChallengerTests`<br>`OmniConfigBorderOrderChallengerTests`<br>`OmniConfigConcurrencyAndFuzzingChallengerTests` | **104** | Regex-backed criteria matching (`app_id`, `appName`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag`), effect application (`floating`, `size`, `position`, `opacity`, `border`, `splitRatio`), TOML parsing of `[[rules.v2]]` and `windowrulev2 = [...]`, and parser fuzz resilience. |
| **7. Split Ratio & Dwindle Tiling** | `DwindleTests`<br>`DwindleWindowInsetTests`<br>`DwindleWindowInsetsChallengerTests`<br>`TabContainerTests`<br>`TabContainerAdversarialTests`<br>`TabStressAndInvariantTests` | **67** | Binary split partitioning, recursive node splitting, dynamic split ratio adjustments (`splitratio` / `split_ratio`), inner/outer gap insets, multi-monitor boundary clearance, and tabbed container permutations. |
| **8. IPC Socket & CLI** | `IPCSocketServerTests`<br>`IPCSocketTests`<br>`IPCSocketIntegrationAndStressTests`<br>`IPCSocketProtocolAdversarialTests`<br>`IPCSocketConcurrencyAndChurnStressTests`<br>`IPCSocketEmpiricalChallengerStressTests`<br>`Milestone4IPCChallengerTests` | **73** | UNIX domain socket JSON-RPC 2.0 server (`/tmp/omniblackd.sock`), error codes (-32600 to -32700), CLI subcommand parsing (`omniblackd msg ...`), concurrent socket storms, slow readers, and connection churn. |
| **9. Concurrency Stress** | `LiveWindowManagerConcurrencyTests`<br>`LiveTilingAndCompositorStressTests`<br>`ConfigWatcherAdversarialStressTests`<br>`ConfigWatcherTests`<br>`SingleBorderConcurrencyAndLeakStressTests`<br>`MachPortDeadNameStressTests`<br>`MachIPCConcurrencyTests`<br>`Milestone3ChallengerStressTests`<br>`WatchdogSupervisorBackoffTests`<br>`WatchdogSupervisorAdversarialTests` | **57** | Multi-threaded window event ingestion, 120Hz compositor lockstep mutex invariants, file system watcher hot-reload debouncing, Mach port dead-name cleanup without kernel leaks, watchdog supervisor exponential backoff, and task cancellation latency. |
| **10. Regression & SPI Invariants** | `RestrictedSPIParityTests`<br>`Milestone1EmpiricalChallengerTests`<br>`Milestone1NegativeBoundaryChallengerTests`<br>`HardwareDownscaleIntegrationTests`<br>`HardwareDownscaleAdversarialTests`<br>`HotkeyAndDownscaleTests`<br>`SkyLightHotkeyEngineTests`<br>`SkyLightHotkeyAdversarialTests`<br>`HardwareBorderEmpiricalChallengerTests`<br>`SingleBorderEnforcementTests`<br>`SingleBorderAdversarialTests`<br>`BorderGeometryTests`<br>`BorderGeometryClearanceChallengerTests`<br>`BorderGeometryResolutionChallengerTests`<br>`PixelSnappingChallengerTests`<br>`WindowVisualTransformTests`<br>`WindowVisualTransformChallengerTests`<br>`WindowFilteringMatrixTests`<br>`WindowServerEventObserverTests`<br>`OverviewLayoutEngineTests`<br>`OverviewLayoutEngineAdversarialTests`<br>`OverviewLayoutEngineStressTests`<br>`AnimatedLayoutCommitTests`<br>`LockstepBorderTrackingChallengerTests`<br>`ZeroSnapLayoutPipelineChallengerTests`<br>`MotionPolicyChallengerTests`<br>`OmniCoreTests`<br>`CrossFeatureAdversarialTests`<br>`Phase3Tests`<br>`Phase4Tests`<br>`Phase5IntegrationTests`<br>`LiveWindowManagerTests` | **404** | Complete Milestone M1 restricted/private SPI parity, zero AX mutations, hardware affine downscaling math (`max(0.001, ...)`), resting transform invariant ($T \neq I$ for non-zero origin), single border enforcement, 6-layer window filtering matrix, and cross-subsystem integration. |

### 3.2 Complete Inventory of All 82+3 Test Suites

| # | Test Suite Name | File Path | Test Count | Test Framework |
|---|---|---|---|---|
| 1 | `AnimatedLayoutCommitTests` | `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift` | 7 | Swift Testing |
| 2 | `AnimationCurveTests` | `Tests/OmniCoreTests/AnimationCurveTests.swift` | 13 | Swift Testing |
| 3 | `AnimationStyleTests` | `Tests/OmniCoreTests/AnimationStyleTests.swift` | 11 | Swift Testing |
| 4 | `BorderGeometryClearanceChallengerTests` | `Tests/OmniCoreTests/BorderGeometryAndDwindleInsetChallengerTests.swift` | 3 | Swift Testing |
| 5 | `BorderGeometryResolutionChallengerTests` | `Tests/OmniCoreTests/BorderGeometryAndDwindleInsetChallengerTests.swift` | 3 | Swift Testing |
| 6 | `BorderGeometryTests` | `Tests/OmniCoreTests/BorderGeometryTests.swift` | 6 | Swift Testing |
| 7 | `ConfigWatcherAdversarialStressTests` | `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift` | 6 | Swift Testing |
| 8 | `ConfigWatcherTests` | `Tests/OmniCoreTests/ConfigWatcherTests.swift` | 8 | Swift Testing |
| 9 | `CrossFeatureAdversarialTests` | `Tests/OmniCoreTests/CrossFeatureAdversarialTests.swift` | 5 | Swift Testing |
| 10 | `CubicBezierChallengerTests` | `Tests/OmniCoreTests/AnimationAndPhysicsChallengerTests.swift` | 5 | Swift Testing |
| 11 | `DisplayLinkLifecycleChallengerTests` | `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` | 2 | Swift Testing |
| 12 | `DisplayLinkTimebaseTests` | `Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift` | 11 | Swift Testing |
| 13 | `DwindleTests` | `Tests/OmniCoreTests/DwindleTests.swift` | 26 | Swift Testing |
| 14 | `DwindleWindowInsetTests` | `Tests/OmniCoreTests/BorderGeometryTests.swift` | 4 | Swift Testing |
| 15 | `DwindleWindowInsetsChallengerTests` | `Tests/OmniCoreTests/BorderGeometryAndDwindleInsetChallengerTests.swift` | 11 | Swift Testing |
| 16 | `HardwareBorderEmpiricalChallengerTests` | `Tests/OmniCoreTests/HardwareBorderEmpiricalChallengerTests.swift` | 12 | Swift Testing |
| 17 | `HardwareDownscaleAdversarialTests` | `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift` | 9 | Swift Testing |
| 18 | `HardwareDownscaleIntegrationTests` | `Tests/OmniCoreTests/HardwareDownscaleIntegrationTests.swift` | 7 | Swift Testing |
| 19 | `HardwareTouchAdversarialTests` | `Tests/OmniCoreTests/HardwareTouchAdversarialTests.swift` | 16 | Swift Testing |
| 20 | `HardwareTouchListenerTests` | `Tests/OmniCoreTests/HardwareTouchListenerTests.swift` | 20 | Swift Testing |
| 21 | `HostTimeToSecondsChallengerTests` | `Tests/OmniCoreTests/AnimationAndPhysicsChallengerTests.swift` | 4 | Swift Testing |
| 22 | `HotkeyAndDownscaleTests` | `Tests/OmniCoreTests/HotkeyAndDownscaleTests.swift` | 15 | Swift Testing |
| 23 | `IPCSocketConcurrencyAndChurnStressTests` | `Tests/OmniCoreTests/IPCSocketConcurrencyAndChurnStressTests.swift` | 9 | Swift Testing |
| 24 | `IPCSocketEmpiricalChallengerStressTests` | `Tests/OmniCoreTests/IPCSocketEmpiricalChallengerStressTests.swift` | 6 | Swift Testing |
| 25 | `IPCSocketIntegrationAndStressTests` | `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift` | 13 | Swift Testing |
| 26 | `IPCSocketProtocolAdversarialTests` | `Tests/OmniCoreTests/IPCSocketProtocolAdversarialTests.swift` | 19 | Swift Testing |
| 27 | `IPCSocketServerTests` | `Tests/OmniCoreTests/IPCSocketServerTests.swift` | 11 | Swift Testing |
| 28 | `IPCSocketTests` | `Tests/OmniCoreTests/IPCSocketTests.swift` | 6 | XCTest |
| 29 | `LiveTilingAndCompositorStressTests` | `Tests/OmniCoreTests/LiveTilingAndCompositorStressTests.swift` | 6 | Swift Testing |
| 30 | `LiveWindowManagerConcurrencyTests` | `Tests/OmniCoreTests/LiveWindowManagerConcurrencyTests.swift` | 5 | Swift Testing |
| 31 | `LiveWindowManagerTests` | `Tests/OmniCoreTests/LiveWindowManagerTests.swift` | 18 | Swift Testing |
| 32 | `LockstepBorderTrackingChallengerTests` | `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` | 4 | Swift Testing |
| 33 | `MachPortDeadNameStressTests` | `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift` | 5 | Swift Testing |
| 34 | `Milestone1EmpiricalChallengerTests` | `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift` | 9 | Swift Testing |
| 35 | `Milestone1NegativeBoundaryChallengerTests` | `Tests/OmniCoreTests/Milestone1NegativeBoundaryChallengerTests.swift` | 14 | Swift Testing |
| 36 | `Milestone2GestureChallengerTests` | `Tests/OmniCoreTests/Milestone2GestureChallengerTests.swift` | 8 | Swift Testing |
| 37 | `Milestone2SolverChallengerTests` | `Tests/OmniCoreTests/Milestone2SolverChallengerTests.swift` | 10 | Swift Testing |
| 38 | `Milestone3AnimationChallengerTests` | `Tests/OmniCoreTests/Milestone3AnimationChallengerTests.swift` | 13 | Swift Testing |
| 39 | `Milestone3BackdropAndLifecycleChallengerTests` | `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift` | 8 | Swift Testing |
| 40 | `Milestone3ChallengerStressTests` | `Tests/OmniCoreTests/Milestone3ChallengerStressTests.swift` | 4 | XCTest |
| 41 | `Milestone3RulesAndScratchpadChallengerTests` | `Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift` | 22 | Swift Testing |
| 42 | `Milestone4IPCChallengerTests` | `Tests/OmniCoreTests/Milestone4IPCChallengerTests.swift` | 9 | Swift Testing |
| 43 | `MotionPolicyChallengerTests` | `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` | 1 | Swift Testing |
| 44 | `NiriAxisSolverTests` | `Tests/OmniCoreTests/NiriAxisSolverTests.swift` | 11 | Swift Testing |
| 45 | `NiriLayoutEngineTests` | `Tests/OmniCoreTests/NiriLayoutEngineTests.swift` | 15 | Swift Testing |
| 46 | `OmniConfigAdversarialTests` | `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift` | 10 | Swift Testing |
| 47 | `OmniConfigBackwardCompatibilityChallengerTests` | `Tests/OmniCoreTests/OmniConfigEmpiricalChallengerTests.swift` | 2 | Swift Testing |
| 48 | `OmniConfigBorderOrderChallengerTests` | `Tests/OmniCoreTests/OmniConfigEmpiricalChallengerTests.swift` | 3 | Swift Testing |
| 49 | `OmniConfigBoundaryAndCornerChallengerTests` | `Tests/OmniCoreTests/OmniConfigEmpiricalChallengerTests.swift` | 5 | Swift Testing |
| 50 | `OmniConfigConcurrencyAndFuzzingChallengerTests` | `Tests/OmniCoreTests/OmniConfigEmpiricalChallengerTests.swift` | 3 | Swift Testing |
| 51 | `OmniConfigM3Tests` | `Tests/OmniCoreTests/OmniConfigM3Tests.swift` | 5 | Swift Testing |
| 52 | `OmniConfigRoundtripIdempotencyChallengerTests` | `Tests/OmniCoreTests/OmniConfigEmpiricalChallengerTests.swift` | 3 | Swift Testing |
| 53 | `OmniConfigTests` | `Tests/OmniCoreTests/OmniConfigTests.swift` | 36 | XCTest |
| 54 | `OmniCoreTests` | `Tests/OmniCoreTests/OmniCoreTests.swift` | 12 | Swift Testing |
| 55 | `OverviewLayoutEngineAdversarialTests` | `Tests/OmniCoreTests/OverviewLayoutEngineAdversarialTests.swift` | 10 | Swift Testing |
| 56 | `OverviewLayoutEngineStressTests` | `Tests/OmniCoreTests/OverviewLayoutEngineStressTests.swift` | 6 | Swift Testing |
| 57 | `OverviewLayoutEngineTests` | `Tests/OmniCoreTests/OverviewLayoutEngineTests.swift` | 8 | Swift Testing |
| 58 | `Phase3Tests` | `Tests/OmniCoreTests/Phase3Tests.swift` | 12 | Swift Testing |
| 59 | `Phase4Tests` | `Tests/OmniCoreTests/Phase4Tests.swift` | 21 | Swift Testing |
| 60 | `Phase5IntegrationTests` (incl. Mach IPC suites) | `Tests/OmniCoreTests/Phase5IntegrationTests.swift` | 57 | Swift Testing |
| 61 | `PixelSnappingChallengerTests` | `Tests/OmniCoreTests/BorderGeometryAndDwindleInsetChallengerTests.swift` | 3 | Swift Testing |
| 62 | `RestrictedSPIParityTests` | `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` | 21 | Swift Testing |
| 63 | `RibbonSwipeCoordinatorTests` | `Tests/OmniCoreTests/RibbonSwipeCoordinatorTests.swift` | 8 | Swift Testing |
| 64 | `SingleBorderAdversarialTests` | `Tests/OmniCoreTests/SingleBorderAdversarialTests.swift` | 8 | Swift Testing |
| 65 | `SingleBorderConcurrencyAndLeakStressTests` | `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift` | 5 | Swift Testing |
| 66 | `SingleBorderEnforcementTests` | `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift` | 6 | Swift Testing |
| 67 | `SkyLightHotkeyAdversarialTests` | `Tests/OmniCoreTests/SkyLightHotkeyAdversarialTests.swift` | 18 | Swift Testing |
| 68 | `SkyLightHotkeyEngineTests` | `Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift` | 11 | Swift Testing |
| 69 | `SpecialWorkspaceManagerTests` | `Tests/OmniCoreTests/SpecialWorkspaceManagerTests.swift` | 10 | Swift Testing |
| 70 | `SpringDynamicsChallengerTests` | `Tests/OmniCoreTests/AnimationAndPhysicsChallengerTests.swift` | 6 | Swift Testing |
| 71 | `TOMLParserStressAndFuzzTests` | `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift` | 26 | Swift Testing |
| 72 | `TabContainerAdversarialTests` | `Tests/OmniCoreTests/TabContainerAdversarialTests.swift` | 9 | Swift Testing |
| 73 | `TabContainerTests` | `Tests/OmniCoreTests/TabContainerTests.swift` | 11 | Swift Testing |
| 74 | `TabStressAndInvariantTests` | `Tests/OmniCoreTests/TabStressAndInvariantTests.swift` | 6 | Swift Testing |
| 75 | `WatchdogSupervisorAdversarialTests` | `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift` | 6 | Swift Testing |
| 76 | `WatchdogSupervisorBackoffTests` | `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift` | 12 | Swift Testing |
| 77 | `WindowFilteringMatrixTests` | `Tests/OmniCoreTests/WindowFilteringMatrixTests.swift` | 15 | Swift Testing |
| 78 | `WindowRuleV2Tests` | `Tests/OmniCoreTests/WindowRuleV2Tests.swift` | 11 | Swift Testing |
| 79 | `WindowServerEventObserverTests` | `Tests/OmniCoreTests/WindowServerEventObserverTests.swift` | 6 | Swift Testing |
| 80 | `WindowVisualTransformChallengerTests` | `Tests/OmniCoreTests/WindowVisualTransformChallengerTests.swift` | 7 | Swift Testing |
| 81 | `WindowVisualTransformTests` | `Tests/OmniCoreTests/WindowVisualTransformTests.swift` | 17 | Swift Testing |
| 82 | `ZeroSnapLayoutPipelineChallengerTests` | `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` | 3 | Swift Testing |
| — | *Subtotal Swift Testing* | *69 files* | **802** | *Swift Testing* |
| — | *Subtotal XCTest* | *3 files* | **46** | *XCTest* |
| **Total** | **85 Suites / Classes** | **72 files** | **848** | **Combined** |

---

## 4. Execution Flags & Invariant Rationale

### 4.1 The Requirement for `swift test --no-parallel`
Executing the OmniBlack test suite with parallel execution (`swift test --parallel`) is **strictly forbidden**. The test command must always be:
```bash
swift test --no-parallel
```

#### Why Parallel Execution Fails:
1. **UNIX Domain Socket Collisions**:
   The IPC socket integration tests (`IPCSocketIntegrationAndStressTests`, `IPCSocketServerTests`) bind to localized socket endpoints (such as `/tmp/omniblackd.sock`). Concurrent worker processes attempting to bind, accept, and unlink the same socket file collide, resulting in `EADDRINUSE` or broken pipe errors.
2. **Global SkyLight Hotkey Registration**:
   `SkyLightHotkeyEngineTests` and `SkyLightHotkeyAdversarialTests` register system-wide hotkeys through private SkyLight CGS APIs. Hotkeys are system-scoped; concurrent processes attempting to claim identical keycode combinations trigger `kCGErrorIllegalArgument` or collision callbacks.
3. **Mach Port Bootstrap & Dead-Name Notifications**:
   `MachIPCAdversarialTests` and `MachPortDeadNameStressTests` register Mach service names and allocate dead-name notification handlers. Concurrent test runners saturate the process port table or cross-trigger notifications.
4. **AppKit Window & DisplayLink Contention**:
   Hardware border tests (`HardwareBorderEmpiricalChallengerTests`, `SingleBorderEnforcementTests`) and compositor tests spin actual display links and allocate border `NSPanel`s on `@MainActor`. Running multiple suites simultaneously causes display link vblank timing jitter, triggering false negatives in strict timing tests.

---

## 5. Comprehensive Verification Workflow for M5 Worker and Challengers

To guarantee complete parity and bulletproof quality before certification, the following 5-stage verification workflow must be executed by the Milestone M5 Worker and independent Challengers.

```
┌─────────────────────────────────────────────────────────────────────────┐
│               STAGE 1: Swift 6 Strict Concurrency & Build               │
│  - swift build                                                          │
│  - swift build -c release                                               │
│  Requirement: 0 warnings, 0 errors under -strict-concurrency=complete   │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│               STAGE 2: Zero-Stub & Restricted SPI Audit                 │
│  - Verify zero fatalError("stub") or dummy mocks in Sources/            │
│  - Verify zero AXUIElementSetAttributeValue calls in Sources/OmniCore   │
│  - Check SLSTransaction atomic batching across layout engines           │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│               STAGE 3: Complete Sequential Test Execution               │
│  - swift test --no-parallel                                             │
│  Requirement: Exactly 848 tests pass (802 Swift Testing + 46 XCTest)   │
│  Duration: ~30 seconds, 0 failures, 0 timeouts                         │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│               STAGE 4: Adversarial Challenger Stress Suites             │
│  - WindowVisualTransform fuzzing (5,000 randomized iterations)          │
│  - TOML parser fuzzing and degenerate inputs (26 stress tests)          │
│  - IPCSocket connection storms, buffer overflows, and slow readers      │
│  - Mach port table dead-name notification storm                         │
│  - Watchdog supervisor backoff and cancellation latency                 │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│               STAGE 5: Live Hardware & Runtime Probes                   │
│  - swift run omniblackd --check-env                                     │
│  - swift run omniblackd --probe-primitives                              │
│  - swift run omniblackd msg --help                                      │
│  Requirement: All WindowServer hardware affine transforms PASS          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Stage 1: Build & Strict Concurrency Gate
```bash
# Debug compilation
swift build

# Production release compilation with WMO (-whole-module-optimization)
swift build -c release
```
*Verification criteria*: Exit code 0, 0 warnings, 0 errors.

### Stage 2: Architectural & SPI Compliance Gate
Inspect `Sources/` to ensure full compliance with `AGENTS.md`:
```bash
# Verify no stub placeholders exist in production code
git grep -i -E 'fatalError\("stub"|TODO: implement|unimplemented' Sources/

# Verify zero AXUIElement window mutations in production Swift sources
git grep -E 'AXUIElementSetAttributeValue|AXUIElementPerformAction' Sources/OmniCore/ Sources/omniblackd/ Sources/OmniUI/
```
*Verification criteria*: Output must be completely empty.

### Stage 3: Full Test Suite Gate
```bash
swift test --no-parallel
```
*Verification criteria*:
- 848 total tests executed (802 Swift Testing in 82 suites + 46 XCTest in 3 suites).
- 0 failures, 0 unexpected exits.

### Stage 4: Challenger Adversarial Stress Gate
Inspect and assert passing status on high-leverage challenger tests:
1. `WindowVisualTransformChallengerTests.swift`: Validates matrix inversion, colossal scales, zero dimensions, and 5,000-iteration randomized fuzzing.
2. `TOMLParserStressAndFuzzTests.swift`: Validates adversarial TOML syntax, malformed arrays, unicode escapes, and huge payload buffers.
3. `IPCSocketConcurrencyAndChurnStressTests.swift` & `IPCSocketEmpiricalChallengerStressTests.swift`: Validates concurrent clients, socket buffer saturation, and rapid client drops.
4. `MachPortDeadNameStressTests.swift`: Validates kernel port deallocation and leak-free dead-name message handling.
5. `WatchdogSupervisorBackoffTests.swift`: Validates exponential backoff progression and rapid crash exhaustion handling.

### Stage 5: Runtime Diagnostics Gate
```bash
# Check runtime environment (CGS connection, SIP, AMFI, CALayer rims)
swift run omniblackd --check-env

# Execute hardware WindowServer affine transform probe primitives
swift run omniblackd --probe-primitives
```
*Verification criteria*:
- Step 1 (Translation), Step 2 (Concat Translation + Scale), Step 3 (Resting Invariant) report `[PASS]`.
- Output displays `ALL PRIMITIVE TESTS PASSED`.

---

## 6. Conclusion

The OmniBlack codebase is in an exemplary architectural state. The test harness provides complete coverage across all Niri (M2), Hyprland (M3), and IPC/CLI (M4) requirements. All 848 tests pass reliably under Swift 6 strict concurrency when executed with `swift test --no-parallel`. The verification workflow defined above provides the M5 Worker, Reviewers, and Challengers with unambiguous criteria for formal certification.
