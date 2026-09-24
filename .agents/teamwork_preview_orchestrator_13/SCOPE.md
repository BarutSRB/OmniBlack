# Scope: Native Client View Layout Resizing Subsystem (OmniBlack)

## Overview & Mission
Implement native client view layout resizing for third-party macOS applications (Chrome, Safari, Calendar, Commander One, etc.) in a SIP-disabled environment without public Accessibility (`AXUIElement`) APIs, replacing texture scale downscaling (`CGAffineTransform(scaleX:scaleY:)` in `WindowTransaction.swift:181-195`). Enable grouped/atomic asynchronous multi-window resizing operations with 1:1 crisp vector rendering and synchronized hit-testing.

## Architecture: Two-Phase Hybrid & Asynchronous Mach MIG Pipeline
1. **Low-Level Private Mach MIG IPC (`OmniBridge`)**:
   - Resolve target application's `"com.apple.axserver"` port via `bootstrap_look_up2` (Restricted Mach SPI).
   - Cleanly deallocates `TASK_BOOTSTRAP_PORT` send right on all lookup paths (0 uref leaks).
   - Construct and dispatch raw Mach messages conforming to `_AXXMIGAccessibilityClientDefs_subsystem` (Routine 860005: `_XSetAttributeValue`, attribute `"AXSize"`, Cocoa window tokens `0x2a..0x30`).
   - Pure Mach message formatting with zero public AX framework calls or links.
   - Bypasses public `HIServices` / `AXUIElement` frameworks completely; adheres strictly to OmniBlack's API hierarchy (Restricted Mach SPI > Private SPI > Public API).

2. **Asynchronous Grouped / Batched Resize Pipeline (`OmniCore`)**:
   - `ClientResizePipeline`: Actor protecting cached Mach ports.
   - Integrates cached port resolution in `resizeAsyncFireAndForget` to avoid uncached lookups on steady-state layout commits.
   - Supports grouped/atomic multi-window geometry batches: dispatches all target window size requests concurrently using structured concurrency (`withTaskGroup`), non-blocking to the main compositor thread.

3. **Compositor Integration & Texture Squashing Elimination (`WindowTransaction.swift`)**:
   - During active dynamic motion (120Hz continuous trackpad gestures / physics animation), retain `SLSTransaction` affine transforms for silky 120Hz frame pacing (`dynamicMotion: true`).
   - For steady-state tiling (`dynamicMotion: false`): reset transform to `.identity` (1:1 crisp native vector rendering with zero texture squashing) and dispatch native client view resizing via `ClientResizePipeline.shared.resizeAsyncFireAndForget`.

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Survey & Channel Benchmarking | 3 Explorers evaluate candidate mechanisms (Mach injection, Raw MIG IPC, CGS event injection) | none | DONE |
| M1 | Mechanism Selection & Architecture Specification | Synthesize findings, update SCOPE.md and interface contracts | M0 | DONE |
| M2 | Native Resizing Engine Implementation in OmniBridge | Low-level C/Swift SPI bindings for client reflow (`OmniBridge_ClientResize.h/.c`, Swift bindings) | M1 | DONE |
| M3 | Compositor Integration in OmniCore & Texture Squashing Replacement | Update WindowTransaction.swift to use native resizing and maintain 1:1 native crisp resolution | M2 | DONE |
| M4 | Grouped/Atomic Resize Pipeline | Asynchronous batching of multi-window geometry updates | M3 | DONE |
| M5 | Review & Empirical Challenger Testing | Concurrency, non-blocking compositor, live app tests (Chrome, Safari, Calendar, Commander One) | M4 | DONE |
| M6 | Forensic Integrity Audit & Final Verification | Binary audit for zero stubs, zero banned AX calls, authentic reflow | M5 | DONE |
