# OmniBlack Binary Reverse Engineering & Ghidra Tooling

This directory houses automated Ghidra reverse engineering scripts and extraction pipelines tailored for macOS display server binaries and private frameworks on Apple Silicon (arm64e / macOS 27+).

---

## Toolchain Prerequisites

- **Ghidra**: Ghidra 12.1.2+ located at `/Applications/ghidra_12.1.2_PUBLIC` (or specified via `$GHIDRA_HEADLESS`).
- **Java Runtime**: OpenJDK 21+ (`/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home` or configured via `$JAVA_HOME`).
- **Python 3**: For catalog synthesis and JSON manipulation (`generate_catalogs.py`).

---

## Included Analysis Scripts

### 1. `run_ghidra_dock_analysis.sh`
Performs headless extraction against `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`.
- Imports `Dock` into a temporary project.
- Executes `DockExtractAutomation.java` without running the full decompiler pipeline (`-noanalysis`), extracting symbols, Mach MIG dispatch tables, and SkyLight imports in seconds.
- Invokes `generate_catalogs.py` to synthesize JSON and Markdown catalogs.

**Usage**:
```bash
./analysis/run_ghidra_dock_analysis.sh [output_directory]
```

### 2. `analyze_binary.sh`
A generic runner to extract symbols, Mach routines, and cross-references from arbitrary macOS frameworks or system binaries:
```bash
# Analyze SkyLight framework:
./analysis/analyze_binary.sh /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight

# Analyze WindowManager framework:
./analysis/analyze_binary.sh /System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager
```

### 3. `DockExtractAutomation.java`
Ghidra Java automation script extending `ghidra.app.script.GhidraScript`.
- **SkyLight Analysis**: Traverses symbols matching `SLS*` and `CGS*`, computes cross-references, and tallies usage metrics.
- **Mach MIG Subsystem Parsing**: Scans for the `com.apple.dock.server` MIG dispatch table (base message ID `96500` through `96551`, 52 routines total) and maps message IDs to server stubs and routine handlers.
- **Spaces & Mission Control**: Extracts calls to `WVExpose`, `FluidGestureController`, and `CGSSpace*`.

### 4. `generate_catalogs.py`
Post-processing Python script that formats raw Ghidra JSON outputs into structured, machine-readable catalogs (`mach_ipc_catalog.json`, `skylight_api_catalog.json`, and human-readable Markdown docs).

---

## Ghidra GUI Tips for Interactive Reversing

When opening `/System/Library/PrivateFrameworks/SkyLight.framework` or `/System/Library/CoreServices/Dock.app` in the Ghidra GUI:
1. **Load Dyld Shared Cache**: macOS system frameworks reside in the dyld shared cache (`/System/Library/dyld/dyld_shared_cache_arm64e`). Ghidra can open extracted dylibs directly or load the shared cache if using the Ghidra DyldSharedCache loader plugin.
2. **Find Universal Owner Check**: Search for string `"com.apple.private.skylight.universal-owner"` or xref to `SLSSetUniversalOwner` / `SLSSetOtherUniversalConnection`.
3. **MIG Subsystem Table**: Navigate to symbol `_dock_subsystem` (address approx `0x1000ba940` on macOS 27 arm64e) to inspect `mig_routine_t` stubs.
