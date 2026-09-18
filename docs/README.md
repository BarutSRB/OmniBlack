# OmniBlack Reverse Engineering & Subsystem Documentation

This directory contains the primary ground-truth reverse engineering documentation, cataloged APIs, Mach IPC specifications, and physical animation parameters for the **OmniBlack** desktop shell and tiling window manager.

---

## Directory Organization

### [01_windowserver/](01_windowserver/)
Deep dive into macOS `WindowServer` and `SkyLight.framework` internals, authorization mechanisms, and private display server functions.
- **[`skylight_api_catalog.md`](01_windowserver/skylight_api_catalog.md)**: Catalog of SkyLight functions, prototypes, calling conventions, and parameter types extracted via Ghidra headless analysis.
- **[`skylight_restricted_entitlements.md`](01_windowserver/skylight_restricted_entitlements.md)**: Analysis of restricted Apple-private entitlements (`com.apple.private.skylight.*`), sandbox flags, and kernel validation checks.
- **[`skylight_unentitled_apis.md`](01_windowserver/skylight_unentitled_apis.md)**: Audited set of SkyLight APIs that can be called safely without elevated entitlements.
- **[`windowserver_auth_and_control.md`](01_windowserver/windowserver_auth_and_control.md)**: WindowServer security handshake, connection validation, and authorization mechanics.
- **[`windowserver_true_entitlement_re.md`](01_windowserver/windowserver_true_entitlement_re.md)**: Binary reverse engineering of WindowServer's entitlement verification logic and AMFI interaction.
- **[`universal_owner_poc_guide.md`](01_windowserver/universal_owner_poc_guide.md)**: Proof-of-concept verification guide for `SLSSetUniversalOwner` and `SLSSetOtherUniversalConnection`.
- **[`EXHAUSTIVE_NATIVE_EXPORT_CATALOG.md`](01_windowserver/EXHAUSTIVE_NATIVE_EXPORT_CATALOG.md)**: Full export catalog of symbols across WindowServer and SkyLight on Apple Silicon.
- **[`SkyLight-comparison.md`](01_windowserver/SkyLight-comparison.md)**: Comparative analysis of SkyLight interfaces across macOS versions.
- **[`Unused-SkyLight-opportunities.md`](01_windowserver/Unused-SkyLight-opportunities.md)**: Opportunities for GPU surface composition, direct layer hosting, and window movement groupings.

### [02_mach_ipc/](02_mach_ipc/)
Analysis of Mach IPC subsystems, bootstrap registration, and Mach message handling.
- **[`dock_analysis.md`](02_mach_ipc/dock_analysis.md)**: Ghidra extraction of Apple's `Dock.app` binary, including its MIG Mach service dispatch table (`com.apple.dock.server`, MsgIDs 96500–96551).
- **[`mach_ipc_catalog.md`](02_mach_ipc/mach_ipc_catalog.md)**: Exhaustive catalog of all 52 Mach MIG routines implemented by `com.apple.dock.server` with exact parameter layouts, sizes, and semantics.
- **[`system_daemons_ipc_audit.md`](02_mach_ipc/system_daemons_ipc_audit.md)**: Audit of all macOS system daemons communicating with Dock and WindowServer over Mach ports.
- **[`spaces_architecture.md`](02_mach_ipc/spaces_architecture.md)**: Spaces and desktop management architecture, detailing how Dock coordinates virtual desktops with WindowServer.

### [03_mission_control/](03_mission_control/)
Reverse-engineered physics models, cubic Bézier tables, and gesture dynamics.
- **[`SPECIFICATION.md`](03_mission_control/SPECIFICATION.md)**: Complete mathematical specification of macOS Mission Control and window animation physics: second-order damped harmonic oscillator, non-interactive easing curves, boundary rubber-banding, and zero-discontinuity ($C^0/C^1$) velocity handoffs.
- **[`MissionControlCurve.swift`](03_mission_control/MissionControlCurve.swift)**: Production Swift implementation of the exact damped spring equations, Bézier parameter tables, and interactive gesture velocity transfer solver.

### [04_hardware_borders/](04_hardware_borders/)
Zero-lag hardware-accelerated window borders using private CoreAnimation runtime properties.
- **[`OmniWMLayerCorners.h`](04_hardware_borders/OmniWMLayerCorners.h)**: Objective-C runtime category header exposing `CALayer.rimColor`, `rimWidth`, `rimOpacity`, and asymmetric `CACornerRadii`.
- **[`OmniWMLayerCorners.m`](04_hardware_borders/OmniWMLayerCorners.m)**: Implementation and dynamic capability validation (`omniwm_layer_border_available()`) for zero-lag hardware green borders.
