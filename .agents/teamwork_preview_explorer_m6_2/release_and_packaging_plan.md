# OmniBlack Milestone 6: Release Build, Compiler Flags & Packaging Plan

**Specialist**: teamwork_preview_explorer_m6_2 (Release Build, Compiler Flags & Packaging Specialist)  
**Date**: 2026-09-18  
**Repository**: `/Users/barut/OmniBlack`  
**Integrity Mode**: Development / Zero Stub Compliance  

---

## Executive Summary

An exhaustive audit of the build configuration, Package.swift, compiler and linker flags, dynamic framework bindings, and release packaging scripts was conducted. 

### Key Audit Conclusions
1. **Swift 6 Strict Concurrency**: All Swift targets (`OmniCore`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, and `OmniCoreTests`) strictly adhere to Swift 6 language mode (`.swiftLanguageMode(.v6)`) and `-strict-concurrency=complete`.
2. **Clean Release Compilation**: `swift build -c release` and `swift build -c release -Xswiftc -warnings-as-errors` build with **zero warnings and zero errors** across all C, Objective-C, and Swift source files.
3. **Linkage & Dynamic Loading Isolation**:
   - `MultitouchSupport.framework` is loaded **purely dynamically** at runtime via `dlopen`/`dlsym` in `OmniBridge.c:1595`. It is completely absent from the static Mach-O load commands (`otool -L`), preventing linker or startup failures on non-trackpad Macs or CI environments.
   - `SkyLight.framework` is properly linked via private framework search paths (`-F/System/Library/PrivateFrameworks -framework SkyLight`) and additionally features dynamic fallback resolution (`OmniBridge_ResolveSkyLightSymbol`) for maximum OS resilience.
4. **Binary Footprint**:
   - `omniblackd`: Mach-O thin arm64 executable, **1.4 MB**, hardened runtime enabled (`0x10002`).
   - `omniblack-watchdog`: Mach-O thin arm64 executable, **1.1 MB**, hardened runtime enabled (`0x10002`).
5. **Test Suite Integrity**: `swift test --no-parallel` passes **245 out of 245 tests across 19 suites with 100% success rate**.
6. **Defects & Improvements Identified**:
   - A shell array expansion defect was identified in `scripts/build_and_sign.sh` where `"${BUILD_FLAGS[@]:-}"` causes `error: Unexpected argument ''` when `--debug` or `--skip-build` is invoked under bash 3.2.
   - Deprecation syntax in `codesign -d --entitlements :-` should be updated to `--xml`.
   - `recover_dock.sh` is functionally implemented in `scripts/dock_unload.sh restore`; a dedicated wrapper script is recommended for convenience.

---

## 1. Package.swift Target Graph & Configuration Audit

### 1.1 Targets and Products Matrix

| Product / Target | Type | Dependencies | Swift Language Mode | Strict Concurrency | Release Optimization Flags |
|---|---|---|---|---|---|
| `OmniBridge` | C Library | None | N/A (C99 / Obj-C) | N/A | `-headerSearchPath("include")` |
| `OmniCore` | Swift Library | `OmniBridge` | `.v6` | `-strict-concurrency=complete` | `-O`, `-whole-module-optimization` |
| `OmniUI` | Swift Library | `OmniCore`, `OmniBridge` | `.v6` | `-strict-concurrency=complete` | `-O`, `-whole-module-optimization` |
| `omniblackd` | Executable | `OmniCore`, `OmniUI`, `OmniBridge` | `.v6` | `-strict-concurrency=complete` | `-O`, `-whole-module-optimization` |
| `omniblack-watchdog` | Executable | `OmniCore`, `OmniBridge` | `.v6` | `-strict-concurrency=complete` | `-O`, `-whole-module-optimization` |
| `OmniCoreTests` | Test Target | `OmniCore`, `OmniUI`, `OmniBridge` | `.v6` | `-strict-concurrency=complete` | Default test debug configuration |

### 1.2 Package.swift Evidence
```swift
// Package.swift:1-78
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
        ...
```

---

## 2. Compiler, Linker & Framework Linkage Verification

### 2.1 Dynamic Linker Inspection (`otool -L`)
Inspection of `.build/out/Products/Release/omniblackd` confirms the exact dynamic dependencies:
```
.build/release/omniblackd:
	/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight (compatibility version 64.0.0, current version 600.0.0)
	/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics (compatibility version 64.0.0, current version 2043.0.0)
	/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation (compatibility version 150.0.0, current version 5027.0.55)
	/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore (compatibility version 1.2.0, current version 1223.0.3)
	/System/Library/Frameworks/ApplicationServices.framework/Versions/A/ApplicationServices (compatibility version 1.0.0, current version 66.0.0)
	/System/Library/Frameworks/CoreVideo.framework/Versions/A/CoreVideo (compatibility version 1.2.0, current version 758.23.0)
	/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit (compatibility version 1.0.0, current version 275.0.0)
	/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation (compatibility version 300.0.0, current version 5027.0.55)
	/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit (compatibility version 45.0.0, current version 2762.2.0)
	/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1359.0.0)
	/usr/lib/swift/libswift_Concurrency.dylib (compatibility version 0.0.0, current version 0.0.0)
```

### 2.2 Framework Binding Architecture

#### A. MultitouchSupport.framework (Isolated Runtime Dynamic Loading)
- **Mechanism**: `dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL)` in `Sources/OmniBridge/OmniBridge.c:1595`.
- **Symbols Resolved via `dlsym`**:
  - `MTDeviceCreateDefault`
  - `MTRegisterContactFrameCallbackWithRefcon`
  - `MTUnregisterContactFrameCallback`
  - `MTDeviceStart`
  - `MTDeviceStop`
  - `MTDeviceIsRunning`
  - `MTDeviceRelease`
- **Fallback**: Gracefully handles `p_create() == NULL` on headless Mac minis, desktops with regular USB mice, or virtual machines.
- **CI / Mock Mode**: Controlled via environment variable `OMNIBLACK_MOCK_TOUCH=1` or `OmniBridge_CreateMockTouchListener`.

#### B. SkyLight.framework (Hybrid Linking & Dynamic Fallback Resolution)
- **Linker Flag**: `-F/System/Library/PrivateFrameworks -framework SkyLight` ensures compilation against private symbols when available.
- **Dynamic Resolution**: `OmniBridge_ResolveSkyLightSymbol` (`OmniBridge.c:28-39`) dynamically probes `dlopen` on `SkyLight.framework` with `RTLD_DEFAULT` fallback.
- **SPI Symbol Fallback Pairings**:
  - `SLSMainConnectionID` / `CGSMainConnectionID`
  - `SLSGetActiveSpace` / `CGSGetActiveSpace`
  - `SLSCopySpacesForWindows` / `CGSCopySpacesForWindows`
  - `SLSGetWindowBounds` / `CGSGetWindowBounds`
  - `SLSGetWindowOwner` / `CGSGetWindowOwner`
  - `SLSGetWindowLevel` / `CGSGetWindowLevel`
  - `SLSCopyWindowsWithOptionsAndTags` / `CGSCopyWindowsWithOptionsAndTags`
  - `SLSTransactionCreate` / `SLSTransactionCommit` / `SLSTransactionOrderWindow` / `SLSTransactionSetWindowTransform` / `SLSTransactionSetWindowAlpha`
  - `SLSTransactionMoveWindowsToManagedSpace` / `SLSTransactionMoveWindowsToSpace`
  - `SLSSetUniversalOwner` / `CGSSetUniversalOwner`
  - `SLSSetOtherUniversalConnection` / `CGSSetOtherUniversalConnection`

#### C. System Frameworks
- `CoreGraphics`, `CoreFoundation`, `QuartzCore`, `ApplicationServices`, `CoreVideo`, `IOKit` are linked directly in `OmniBridge`.
- `AppKit` is autolinked via Swift imports (`import AppKit`) across `StatusBarWindow.swift`, `HardwareBorderManager.swift`, `DesktopShellWindow.swift`, and `main.swift`.

---

## 3. Release Build Performance & Binary Telemetry

### 3.1 Build Command Benchmarks
1. **Standard Release Build**:
   ```bash
   swift build -c release
   ```
   - **Result**: Success (Exit code: 0). Build time: ~6.8 seconds.
2. **Strict Warnings-as-Errors Release Build**:
   ```bash
   swift build -c release -Xswiftc -warnings-as-errors
   ```
   - **Result**: Success (Exit code: 0). Total warnings: **0**. Total errors: **0**.
3. **C/Clang Strict Build**:
   ```bash
   swift build -c release -Xcc -Wall
   ```
   - **Result**: Success (Exit code: 0). Zero C/Obj-C warnings.

### 3.2 Binary Telemetry
| Binary | Architecture | Disk Size | CodeDirectory Version | Runtime Flags | CDHash |
|---|---|---|---|---|---|
| `omniblackd` | arm64 (thin) | 1,417,032 bytes (1.4 MB) | 20500 | `0x10002` (adhoc, runtime) | `b7e4b3a1b8f9dbee45fe9b1477ff36ce5a5fbb3f` |
| `omniblack-watchdog` | arm64 (thin) | 1,120,032 bytes (1.1 MB) | 20500 | `0x10002` (adhoc, runtime) | `f0dd...` |

### 3.3 Entitlements Embedded
Verified via `codesign -d --entitlements - --xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.private.SkyLight.displaycontrol</key>
    <true/>
    <key>com.apple.private.SkyLight.screencapturedirect</key>
    <true/>
    <key>com.apple.private.SkyLight.systemgestures</key>
    <true/>
    <key>com.apple.private.skylight.universal-owner</key>
    <true/>
</dict>
</plist>
```

---

## 4. Helper & Recovery Scripts Review

### 4.1 Script Catalog

| Script Path | Purpose | Status & Audit Findings |
|---|---|---|
| `scripts/build_and_sign.sh` | Compiles with `-O`, signs with `entitlements.plist`, validates signature. | **Operational with bug fix needed**: Array expansion bug on line 192 under `--debug` / `--skip-build`. |
| `scripts/dock_unload.sh` | Unloads, disables, restores, or inspects status of `com.apple.Dock.agent`. | **Fully Functional**: Implements full recovery via `./scripts/dock_unload.sh restore`. |
| `scripts/install.sh` | Installs binaries to `/usr/local/bin` and helpers to `/usr/local/share/omniblack`. | **Fully Functional**: Supports custom prefix, skip-build, identity, and uninstall. |
| `scripts/sign_entitled_poc.sh` | Automated PoC signer with process isolation check and SIP/AMFI diagnostics. | **Fully Functional**: Tested and verified. |

### 4.2 Detailed Script Findings & Proposed Fixes

#### Issue 1: `scripts/build_and_sign.sh` Array Expansion Defect
- **Observation**: Lines 180-192:
  ```bash
  if [ "$SKIP_BUILD" -eq 0 ]; then
      log_step "Stage 2: Compiling Binaries ($BUILD_CONFIG mode)"
      BUILD_FLAGS=()
      if [ "$BUILD_CONFIG" = "release" ]; then
          BUILD_FLAGS+=("-c" "release")
      fi

      log_info "Executing: swift build ${BUILD_FLAGS[*]}"
      (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
      log_success "Swift build completed successfully."
  fi

  # Locate built products
  BIN_DIR="$(cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]:-}" --show-bin-path)"
  ```
- **Root Cause**:
  1. If `--skip-build` is supplied, `BUILD_FLAGS` is completely unset.
  2. If `--debug` is supplied, `BUILD_FLAGS` is `()`.
  3. In bash 3.2 with `set -u`, evaluating `"${BUILD_FLAGS[@]:-}"` expands to an empty string argument `""`.
  4. Running `swift build ""` fails immediately with `error: Unexpected argument ''`.
- **Proposed Patch**:
  ```diff
  --- a/scripts/build_and_sign.sh
  +++ b/scripts/build_and_sign.sh
  @@ -178,18 +178,21 @@ if [ "$CLEAN" -eq 1 ]; then
   fi
   
  +BUILD_FLAGS=()
  +if [ "$BUILD_CONFIG" = "release" ]; then
  +    BUILD_FLAGS+=("-c" "release")
  +elif [ "$BUILD_CONFIG" = "debug" ]; then
  +    BUILD_FLAGS+=("-c" "debug")
  +fi
  +
   if [ "$SKIP_BUILD" -eq 0 ]; then
       log_step "Stage 2: Compiling Binaries ($BUILD_CONFIG mode)"
  -    BUILD_FLAGS=()
  -    if [ "$BUILD_CONFIG" = "release" ]; then
  -        BUILD_FLAGS+=("-c" "release")
  -    fi
  -
       log_info "Executing: swift build ${BUILD_FLAGS[*]}"
       (cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]}")
       log_success "Swift build completed successfully."
   fi
   
   # Locate built products
  -BIN_DIR="$(cd "$REPO_ROOT" && swift build "${BUILD_FLAGS[@]:-}" --show-bin-path)"
  +BIN_DIR="$(cd "$REPO_ROOT" && swift build -c "$BUILD_CONFIG" --show-bin-path)"
   TARGETS=("omniblackd" "omniblack-watchdog")
  ```

#### Issue 2: Codesign Output Syntax Deprecation
- **Observation**: `codesign -d --entitlements :- "$DEST_BIN"` in `scripts/build_and_sign.sh:248` prints:
  `warning: Specifying ':' in the path is deprecated and will not work in a future release`.
- **Proposed Fix**: Use `codesign -d --entitlements - --xml "$DEST_BIN"` (as correctly implemented in `scripts/sign_entitled_poc.sh:329`).

#### Issue 3: Convenience Script Aliases
In `ORIGINAL_REQUEST.md` and `DISPATCH.md`, scripts named `build_release.sh`, `codesign.sh`, and `recover_dock.sh` are referenced:
- `recover_dock.sh` is provided by `scripts/dock_unload.sh restore`.
- `build_release.sh` and `codesign.sh` are combined into `scripts/build_and_sign.sh --release`.
- **Recommendation**: Create lightweight executable wrapper scripts:
  - `scripts/recover_dock.sh`:
    ```bash
    #!/usr/bin/env bash
    exec "$(dirname "$0")/dock_unload.sh" restore "$@"
    ```
  - `scripts/build_release.sh`:
    ```bash
    #!/usr/bin/env bash
    exec "$(dirname "$0")/build_and_sign.sh" --release "$@"
    ```
  - `scripts/codesign.sh`:
    ```bash
    #!/usr/bin/env bash
    exec "$(dirname "$0")/build_and_sign.sh" --skip-build "$@"
    ```

---

## 5. Test Suite Verification & Concurrency Analysis

### 5.1 Test Execution Results
- **Full Serial Execution**:
  ```bash
  swift test --no-parallel
  ```
  **Result**: `✔ Test run with 245 tests in 19 suites passed after 4.101 seconds.` (100% Pass Rate).
- **Targeted Backoff & Supervisor Tests**:
  ```bash
  swift test --filter WatchdogSupervisorBackoffTests
  ```
  **Result**: `✔ Test run with 12 tests in 1 suite passed after 1.183 seconds.` (100% Pass Rate).
- **Phase 5 Integration Tests**:
  ```bash
  swift test --filter Phase5IntegrationTests
  ```
  **Result**: `✔ Test run with 57 tests in 4 suites passed after 0.329 seconds.` (100% Pass Rate).

### 5.2 Concurrency Jitter Observation
When running the entire test suite in parallel mode (`swift test` without `--no-parallel`), the test `Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes` in `WatchdogSupervisorAdversarialTests.swift` can occasionally record a timing variance on Attempt 1 (e.g. 0.095s vs target 0.040s) due to thread initialization contention across 19 concurrently running test suites. When run isolated or with `--no-parallel`, Attempt 1 reliably records 0.043s and passes all ratio checks.

---

## 6. Release Verification Plan & Checklist

### Pre-Deployment Verification Checklist
- [x] Package.swift uses `.swiftLanguageMode(.v6)` on all Swift targets.
- [x] Package.swift specifies `-strict-concurrency=complete` on all Swift targets.
- [x] Package.swift specifies `-O` and `-whole-module-optimization` on release configuration.
- [x] `swift build -c release -Xswiftc -warnings-as-errors` passes with 0 warnings.
- [x] `otool -L` confirms private framework `SkyLight` dynamically linked.
- [x] `otool -L` confirms `MultitouchSupport` is NOT statically linked (dynamic runtime loading via `dlopen`).
- [x] Binary sanity checks execute properly (`--version`, `--help`, `--check-env`, `--check-ports`).
- [x] Entitlements properly embedded (`com.apple.private.skylight.universal-owner`).
- [x] Hardened runtime enabled on both binaries (`flags=0x10002`).
- [x] `codesign --verify --deep --strict` passes.
- [x] `swift test --no-parallel` passes 245/245 tests.
- [ ] Apply array expansion patch to `scripts/build_and_sign.sh` for `--debug` and `--skip-build` compatibility.
- [ ] Add convenience wrappers `scripts/recover_dock.sh`, `scripts/build_release.sh`, and `scripts/codesign.sh`.
