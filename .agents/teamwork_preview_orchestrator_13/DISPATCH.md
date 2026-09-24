## 2026-09-22T19:22:00Z

Reverse engineer and implement a native window and view layout resizing mechanism for third-party macOS applications into OmniBlack without texture squashing or public Accessibility (`AXUIElement`) APIs, operating faster than standard AX dispatch and enabling atomic/grouped multi-window resizes in an environment with SIP disabled.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Reverse-Engineer and Implement Native Client View Layout Resizing
Investigate and benchmark viable mechanisms (evaluating in-process injection via Mach task ports/hooks, raw AX Mach message/MIG IPC bypassing the public AX framework, and WindowServer CGS connection event injection) to command third-party applications to reflow their internal view hierarchies to arbitrary requested dimensions, selecting the fastest and most robust path.

### R2. Replace Texture Transform Squashing in OmniCore
Replace the hardware scale downscaling fallback (`CGAffineTransform(scaleX:scaleY:)` in `WindowTransaction.swift:137–146`) with real view layout resizing so windows are tiled with true physical dimensions and crisp vector text rendering rather than blurry scaled backing textures or un-tiled small windows.

### R3. High-Performance and Grouped/Atomic Resize Pipeline
Provide an asynchronous or batched resize pipeline that supports atomic or grouped multi-window geometry adjustments and outperforms standard `kAXSizeAttribute` dispatch without blocking the main compositor thread.

## Acceptance Criteria

### Functional Verification on Live Applications
- [ ] Successfully resizes and triggers internal view reflow on running third-party macOS applications including Chrome, Safari, Calendar, and Commander One.
- [ ] Windows expand and shrink to arbitrary requested dimensions without aspect ratio distortion, un-tiled dead spaces, or decoupled mouse hover/click hit targets.
- [ ] Backing surfaces render at 1:1 crisp native resolution with zero texture downscaling transforms applied during steady-state tiling.

### Architecture & Compliance
- [ ] Strict adherence to OmniBlack's API selection hierarchy: zero public Accessibility API calls (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, and `OmniBridge_SetWindowSize` remain strictly banned in `RestrictedSPIParityTests.swift`).
- [ ] Grouped/atomic multi-window resizing operations execute without locking or blocking the compositor's main thread.
- [ ] Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) with 0 compiler warnings and 0 errors across all production and test targets (`swift build` and `swift test` succeed).
