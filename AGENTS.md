# OmniBlack Agent Guidelines & Rules

## API Selection Hierarchy (CRITICAL)

When implementing or modifying system integrations, window management, IPC, input handling, or shell functionality, adhere strictly to the following API selection priority:

1. **Restricted API (Most Preferred — 1st Choice)**
   - Always prefer restricted APIs and SPIs (e.g., entitlement-gated system calls, restricted Mach bootstrap check-ins like `com.apple.dock.server`, SIP-protected interfaces, restricted MIG routines, and private entitlement-backed services).
   - If a restricted API exists for what is needed, it **must** be chosen above all other options.

2. **Private API (Second Best — 2nd Choice)**
   - Use private frameworks and undocumented SPIs (e.g., `SkyLight.framework` CGS/SLS symbols, `MultitouchSupport.framework`, private CoreGraphics / WindowServer functions loaded dynamically or via bridging headers) **only if** there is no restricted API available for what is needed.

3. **Public API (Last Resort — Fully Avoid)**
   - Public APIs (e.g., public AppKit/Cocoa, standard CoreGraphics `CGWindowList*`, Accessibility `AXUIElement*`, public Carbon APIs) are the least preferred and should be **fully avoided** whenever a restricted or private alternative exists. Public APIs should only be considered as an absolute last resort when neither restricted nor private APIs can achieve the requirement.

---

## External Compositor Boundary

- OmniBlack must remain outside managed application processes. Do not use per-application injection, resident client agents, method swizzling, or application-memory patching as the window-management backend.
- Investigate restricted ownership and macOS compositor/protocol changes instead. Changing server presentation bounds or scaling a surface does not establish native client layout or redraw at the requested size.

## Code Quality & Engineering Guidelines

- **Swift 6 Strict Concurrency**: All Swift code must comply with Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`) with zero warnings and zero errors.
- **Zero Stub Policy**: Production paths (`Sources/`) must contain real, functional implementations. Avoid empty placeholders, dummy returns (e.g. blanket dummy `KERN_SUCCESS`), or simulated behavior in production targets.
- **Atomic Operations**: WindowServer and layout transactions must be batched atomically (e.g., via `SLSTransaction`).
- **Resilience & Watchdog**: IPC services must handle port invalidation, dead-name cleanup, and rapid crash recovery with backoff.

## Build & Test Commands

- Build debug: `swift build`
- Build release: `swift build -c release`
- Run tests: `swift test`
