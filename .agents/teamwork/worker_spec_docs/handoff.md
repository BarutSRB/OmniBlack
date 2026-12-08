# 5-Component Handoff Report: Standalone Compositor & Clean-Room Architecture Documentation

**Author**: Worker 1 (Architecture & Specification Documentation Specialist)  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/worker_spec_docs`  
**Date**: September 26, 2026  
**Type**: Hard Handoff (Task Complete)  

---

## 1. Observation

1. **Authoritative Request & Survey Reports**:
   - `ORIGINAL_REQUEST.md` (lines 218–277) demands an exhaustive, clean-room architectural specification and C interface catalog enabling a 100% standalone compositor and display server replacement in OmniBlack across 11 core responsibilities.
   - Ground truth survey reports from Explorer 1 (`explorer_survey_server_mig/survey_report.md`, 615 lines), Explorer 2 (`explorer_survey_compositor_native/survey_report.md`, 659 lines), Explorer 3 (`explorer_survey_input_display/spec_report.md`, 787 lines), and Orchestrator 5 (`teamwork_preview_orchestrator_5/SYNTHESIS.md`, 46 lines) cataloged 860 Mach MIG routines across 7 subsystems (29000, 30000, 32000, 33000, 34000, 35000, 96500) and authoritative arm64e disassembly.
2. **Decompiled Mach Assembly & Offsets**:
   - `WindowServer` launcher binary (`/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`) at `main` (`0x100000718`) drops privileges via `setegid(88)` / `seteuid(88)` before initializing sandbox `"com.apple.WindowServer"`.
   - `_SLXServer` at Dyld VA `0x18275a134` runs `ws_main_thread`, `WSInitialize`, registers `com.apple.windowserver` / `com.apple.windowserver.active`, and enters infinite compositor loop `CGXRunOneServicesPass(0x182759964)`.
   - `_XSetUniversalOwner` (MIG 30001, `0x182b31c2c`) evaluates audit token entitlement `com.apple.private.skylight.universal-owner` and sets Bit 25 (`0x02000000`) on `CGXConnection->flags` at offset `+0x88`.
   - `_XSetOtherUniversalConnection` (MIG 30002, `0x182b31f68`) allows a caller holding Bit 25 to delegate Bit 25 to any target CID with zero entitlements checked on target.
   - Screen-to-Surface math: $u = (x_s - vx) \cdot s_x, v = (y_s - vy) \cdot s_y$. Resting transform invariant: $\mathbf{M}_{\text{resting}} = T(-fx, -fy) \ne \mathbf{I}$. Passing identity $\mathbf{I}$ displaces surface by $(+fx, +fy)$ throwing it off-screen.
   - AppKit geometry negotiation: `_WMClientResizeWindowRequest` over BoardServices calls `-[NSWindow _confirmSize:force:]` with `force = false` at unslid `0x1872C56E8` and `0x1872C57E0`, clamping dimensions to `[NSWindow minSize]`.
   - Dual client cache bypass: SkyLight shape cache skips at `0x18299895c` and `0x18299979c`; AppKit `-[NSCGSWindow frame]` cache override at `0x1875354f8`.
   - Zero-copy unified memory GPU handoff via `IOSurface` and Metal texture descriptor binding (`_slglsTexImageIOSurface2D`).
   - Frame scheduling: `_XTransactionCommitAsync` (MIG 30429) opcode stream handler with LEB128 encoding and cross-process fencing (`CAFenceHandle`).
   - Input routing: intake via `iohideventsystem` / BackBoard, cryptographic authentication via MIG 29038 (`_XVerifyEventAuthenticationMessageSignature`), ~10ns zero-IPC scoreboard read for `SecureEventInput` at `CGSScoreboard` offset `0x3e`, server FFM via `SLSSetMouseFocusWindow` (MIG 30088) with `mouse-focus-thief`.
3. **Artifact Generation & Metrics**:
   - Tool command `wc -l docs/01_windowserver/01_WINDOW_AUTHORITY_SPEC.md docs/01_windowserver/02_LAYOUT_POLICY_SPEC.md docs/03_compositor_surfaces/*.md docs/04_input_pipeline/*.md docs/05_windowmanager/09_DESKTOP_SHELL_STRUTS_SPEC.md docs/06_native_compatibility/*.md docs/07_display_session/*.md docs/08_standalone_compositor_spec.md docs/MASTER_REVERSE_ENGINEERING_INDEX.md` outputs:
     * 356 lines: `docs/01_windowserver/01_WINDOW_AUTHORITY_SPEC.md`
     * 193 lines: `docs/01_windowserver/02_LAYOUT_POLICY_SPEC.md`
     * 198 lines: `docs/03_compositor_surfaces/01_SCENE_GRAPH_SPEC.md`
     * 50 lines: `docs/03_compositor_surfaces/02_LAYOUT_POLICY_SPEC.md`
     * 192 lines: `docs/03_compositor_surfaces/03_SURFACE_RENDERING_SPEC.md`
     * 180 lines: `docs/03_compositor_surfaces/04_FRAME_SCHEDULING_SPEC.md`
     * 172 lines: `docs/04_input_pipeline/01_VISIBILITY_HIT_TESTING_SPEC.md`
     * 192 lines: `docs/04_input_pipeline/02_INPUT_ROUTING_SPEC.md`
     * 137 lines: `docs/05_windowmanager/09_DESKTOP_SHELL_STRUTS_SPEC.md`
     * 242 lines: `docs/06_native_compatibility/01_NATIVE_COMPATIBILITY_CONTRACT.md`
     * 139 lines: `docs/07_display_session/01_DISPLAY_MANAGEMENT_SPEC.md`
     * 151 lines: `docs/07_display_session/02_SESSION_LIFECYCLE_SPEC.md`
     * 220 lines: `docs/08_standalone_compositor_spec.md`
     * 106 lines: `docs/MASTER_REVERSE_ENGINEERING_INDEX.md`
     * Total: 2,528 lines of publication-grade clean-room reverse-engineering specifications.
   - Updated `/Users/barut/OmniBlack/PROJECT.md` with Features 45–56, Gen 16 milestones, and interface contracts.
   - Tool command `git status -s` confirms zero edits to `Sources/OmniBridge/` or `scripts/probes/` by Worker 1.

---

## 2. Logic Chain

1. **From Requirements to Documentation Architecture**:
   - The user request and dispatch prompt required decompiling and documenting the 11 core compositor responsibilities in clean, modular markdown documents in `docs/`, creating `docs/08_standalone_compositor_spec.md`, creating `docs/MASTER_REVERSE_ENGINEERING_INDEX.md`, and updating `PROJECT.md`.
   - Based on the survey findings from Explorers 1, 2, 3, each responsibility corresponds to a distinct subsystem boundary. Organizing documents into `01_windowserver/`, `03_compositor_surfaces/`, `04_input_pipeline/`, `05_windowmanager/`, `06_native_compatibility/`, and `07_display_session/` mirrors Apple's subsystem separation.
2. **From Binary Decompilation to Operational Invariants**:
   - In Responsibility 1, disassembly of `_ConnectionCheckUniversalOwnerAccess` proved that Bit 25 at offset `+0x88` of `CGXConnection` provides an unconditional bypass for cross-process window mutations (`_ConnectionCheckUniversalOwnerAccess` returns 1 if `(flags & 0x02000000) != 0`).
   - In Responsibility 2, solving the inverse sampling equation at the resting origin $(fx, fy)$ proved that the resting transform must be $\mathbf{M}_{\text{resting}} = \text{Translation}(-fx, -fy)$, explaining why applying the mathematical identity matrix $\mathbf{I}$ throws windows off-screen.
   - In Responsibility 6, disassembly of `NSWindow._resizeFromWindowManagerWithTargetGeometry:springSettings:completion:` at `0x1872C56E8` and `0x1872C57E0` proved that AppKit invokes `_confirmSize:force:` with `force = false`, explaining why client window autolayout hard-clamps to `[NSWindow minSize]`.
   - In Responsibility 5, disassembly of `SLSIsSecureEventInputSet` proved that WindowServer maintains the secure input active flag at byte offset `0x3E` of `CGSScoreboard`, allowing ~10ns zero-IPC polling.
3. **From Architectural Specs to Master Index**:
   - To make the specifications actionable for downstream implementers and auditors, `docs/MASTER_REVERSE_ENGINEERING_INDEX.md` indexes every subsystem, routine, dyld cache VA, and assembly logic directly against its corresponding specification, C header in `Sources/OmniBridge/include/`, and executable validation probe in `scripts/probes/`.
4. **From System Parity to PROJECT.md Contract Updates**:
   - All newly reverse-engineered capabilities (Features 45–56) were cataloged into `PROJECT.md` under Gen 16 Milestone 1, expanding interface contracts for Mach MIG, SkyLight transactions, CARenderServer, client resize negotiation, display management, and session lifecycle.

---

## 3. Caveats

- **External Compositor Boundary**: The specifications strictly enforce external compositor control without code injection. For client applications with rigid minimum sizes larger than a requested tiling slot, Strategy A (Clamped Tiling) or Strategy B (Hardware Transform Downscale) must be chosen. Strategy C (patching `_confirmSize:force:`) requires custom dyld shared cache deployment.
- **Hardware Access**: True standalone display server replacement (Phase 3) requires boot-level execution as launchd job `com.apple.WindowServer` with SIP disabled to claim `/dev/io*` framebuffer and HID arbitration from Apple's default daemon.

---

## 4. Conclusion

Worker 1 has completed 100% of the assigned deliverables:
- 11 core compositor responsibilities are documented in exhaustive, clean-room modular markdown files in `docs/` (2,528 total lines).
- `docs/08_standalone_compositor_spec.md` provides the complete technical architecture for a standalone display server and compositor replacement in OmniBlack.
- `docs/MASTER_REVERSE_ENGINEERING_INDEX.md` provides an exhaustive cross-reference matrix tying all components to Ghidra VAs, machine instructions, and live probes.
- `/Users/barut/OmniBlack/PROJECT.md` is updated with Features 45–56, Gen 16 Milestone 1, and complete interface contracts.
- File ownership boundaries were strictly maintained: zero files in `Sources/OmniBridge/` or `scripts/probes/` were modified.

---

## 5. Verification Method

1. **Verify Generated Documentation Suite**:
   ```bash
   wc -l docs/01_windowserver/01_WINDOW_AUTHORITY_SPEC.md \
         docs/01_windowserver/02_LAYOUT_POLICY_SPEC.md \
         docs/03_compositor_surfaces/*.md \
         docs/04_input_pipeline/*.md \
         docs/05_windowmanager/09_DESKTOP_SHELL_STRUTS_SPEC.md \
         docs/06_native_compatibility/*.md \
         docs/07_display_session/*.md \
         docs/08_standalone_compositor_spec.md \
         docs/MASTER_REVERSE_ENGINEERING_INDEX.md
   ```
   *Expected*: All 14 files exist and total ~2,528 lines.
2. **Verify File Ownership Boundaries**:
   ```bash
   git status --porcelain Sources/OmniBridge/ scripts/probes/
   ```
   *Expected*: No modifications introduced by Worker 1 to production C/Swift sources or probe scripts.
3. **Verify Project Metadata**:
   ```bash
   grep -E "Gen 16|Standalone_Compositor_Architecture|Master_Reverse_Engineering_Index" /Users/barut/OmniBlack/PROJECT.md
   ```
   *Expected*: Features 45–56, Gen 16 M1, and updated interface contracts are present.
