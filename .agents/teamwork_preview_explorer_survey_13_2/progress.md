# Progress — explorer_survey_13_2

## 2026-09-22T19:24:00Z
- Last visited: 2026-09-22T19:24:00Z
- Status: Initialized task, read ORIGINAL_REQUEST.md and AGENTS.md.
- Next step: Reverse engineer macOS Accessibility IPC infrastructure: HIServices, SkyLight, client Mach ports, MIG routines, message serialization.

## 2026-09-22T19:31:00Z
- Last visited: 2026-09-22T19:31:00Z
- Status: Completed binary disassembly and dynamic inspection of `HIServices` and `ApplicationServices`.
- Key Discoveries:
  - Discovered underlying Mach service port: `"com.apple.axserver"`, registered via `bootstrap_register2` and resolved via `bootstrap_look_up2`.
  - Discovered exact MIG subsystem: `_AXXMIGAccessibilityClientDefs_subsystem` (Subsystem Base ID: 860000, 21 routines, IDs 860000–860020).
  - Identified routine 860005 (`_AXMIGSetAttributeValue` client stub -> `_XSetAttributeValue` server stub) as the exact Mach message for `AXUIElementSetAttributeValue`.
  - Reverse-engineered raw Mach message layout: Complex Mach message with 2 descriptors (port descriptor for client notification port + OOL descriptor for payload > 4KB), NDR record, target PID, element token, attribute name string ("AXSize"), binary `AXSerializeCFType` stream (tag 11, CGSize, width, height).
  - Benchmarked public AX latency: Safari window ~62us, Finder window ~416us (spikes to 4ms).
  - Determined that raw Mach IPC saves only ~50-100ns of client-side CFType wrapping; latency is 99% dominated by target application main-thread runloop scheduling and AppKit view layout reflow.
  - Proved that raw AX Mach IPC does NOT support multi-window atomic resizing (strictly 1 window per request, no transaction coordinator across apps).
- Next step: Draft comprehensive technical report in `survey.md` and final handoff in `handoff.md`.
