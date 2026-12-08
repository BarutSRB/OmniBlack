# Original User Request

## 2026-09-24T11:24:55Z

Conduct a comprehensive, full deep-dive reverse engineering investigation into macOS Spotlight's UI architecture, window mechanics, and motion/spring animations, and produce an exhaustive comparative gap analysis detailing exactly what `Barut/OmniWM/OmniWM` (specifically its `CommandPalette` subsystem) is missing. This is strictly a read-only reverse engineering, inspection, and architectural analysis task; do not modify or edit any existing codebase source files.

Working directory: `/Users/barut/OmniWM/OmniWM`
Integrity mode: development

## Requirements

### R1. Deep-Dive Reverse Engineering of macOS Spotlight UI & Animation Pipeline
Reverse engineer the internal architecture and runtime behavior of macOS Spotlight (specifically `Spotlight.app`, `SpotlightUIInternal.framework`, `SpotlightUIShared.framework`, `SearchUI.framework`, and WindowServer/Dock coordination on macOS 27.2). Analyze and document:
1. **Windowing & Compositor Mechanics**:
   - `SpotlightUIInternal.FluidWindow` and `FluidWindowContainer` implementation, backing surface allocation, window levels, window attributes, and shadow hierarchies.
   - WindowServer / Dock IPC coordination via restricted Mach services (`DockGestureXPCClient`, `CGSWindowID` registration via `windowCreated`).
2. **Animation & Physics Engine**:
   - `SwiftUI.FluidSpringAnimation`, `WindowAnimationCoordinator`, `WindowInvocationAnimationDriver`, and `WindowInvocationState`.
   - Exact physical parameters (mass, stiffness, damping ratio, initial velocity) for invocation, expand/collapse, and interactive gesture tracking.
   - Frame and layer interpolation mechanics: how content resizing occurs smoothly without visual jumps or AppKit frame hitching (`IsolatedAnimatableContent`, `WindowAnimatedHeightModifier`, `WindowAnimatedWidthModifier`).
3. **Visual Materials & Morphology**:
   - Solarium / Liquid Glass shaders and materials (`GlassEffect`, `GlassElementPreferenceKey`).
   - Dynamic blur radius, vibrancy blending modes, and continuous morphing between the compact search field capsule and the expanded results container.

### R2. OmniWM (`Barut/OmniWM/OmniWM`) Command Palette Architectural Audit
Perform a thorough inspection and architectural audit of `Barut/OmniWM/OmniWM`'s Command Palette implementation (`Sources/OmniWM/UI/CommandPalette/`):
1. **Window Lifecycle & Presentation**:
   - Inspect `CommandPalettePanel.swift`, `CommandPaletteController.swift`, `CommandPaletteView.swift`, and supporting files.
   - Evaluate the `NSPanel` setup (`.floating` window level, style masks, backing store, shadow behavior).
2. **Animation & Motion Deficits**:
   - Audit current transition mechanisms (`NSAnimationContext.runAnimationGroup`, fixed duration curves like 0.2s/0.3s/0.626s easeIn/easeOut).
   - Evaluate window frame resize performance, visual clipping, and lack of spring physics / velocity preservation.
3. **UI & Material Deficits**:
   - Analyze background materials (`omniGlassEffect`), discrete shape switching (Capsule to RoundedRectangle), and content layout during expansion.
   - Review adherence to OmniBlack's API Selection Hierarchy (restricted/private CGS APIs vs AppKit public APIs).

### R3. Comparative Gap Analysis & Implementation Blueprint
Produce an in-depth, structured markdown report saved directly to `docs/spotlight_gap_analysis.md`:
1. **Feature & Architecture Comparison Matrix**:
   - Direct feature-by-feature and primitive-by-primitive comparison between Spotlight and OmniWM.
2. **Root Cause Analysis of OmniWM Limitations**:
   - Precise technical explanation of why OmniWM exhibits visual roughness, timing mismatches, or layout stutters during expand/collapse and dismissal compared to Spotlight.
3. **Target Architecture & Engineering Blueprint**:
   - Step-by-step recommendations and Swift 6 architectural designs for upgrading OmniWM to match Spotlight's fluid performance (e.g. adopting fluid spring curves, CGS transaction batching, proper layer-backed morphology, and decoupled height drivers).
4. **Strict Read-Only Enforcement**:
   - Absolutely no production code files, tests, or build configurations in `Barut/OmniWM/OmniWM` or `OmniBlack` may be modified. Only `docs/spotlight_gap_analysis.md` should be generated.

## Acceptance Criteria

### Spotlight Reverse Engineering Depth
- [ ] Accurately documents the decompiled and runtime structure of `SpotlightUIInternal` (`FluidWindow`, `WindowAnimationCoordinator`, `WindowInvocationAnimationDriver`, `WindowSizingCoordinator`, `GlassEffect`, `DockGestureXPCClient`).
- [ ] Specifies the exact spring animation parameters (damping, stiffness, mass/response) and velocity preservation algorithms used by Spotlight.
- [ ] Details the compositor/WindowServer interactions used by Spotlight to achieve seamless window rendering and sizing.

### OmniWM Gap Analysis Completeness
- [ ] Audits all 11 source files in `Sources/OmniWM/UI/CommandPalette/` against the reverse-engineered Spotlight specifications.
- [ ] Identifies every concrete architectural discrepancy (e.g., AppKit frame animation vs CGS layer animation, fixed duration vs fluid spring, discrete clipping vs continuous morphology).

### Report Quality & Codebase Safety
- [ ] Complete comparative report generated at `docs/spotlight_gap_analysis.md` with clear sections: Executive Summary, Architectural Comparison Matrix, Spotlight Reverse-Engineered Deep Dive, OmniWM Audit & Deficit Analysis, and Actionable Recommendations.
- [ ] Zero code changes made to any existing `.swift`, `.plist`, `Package.swift`, or other configuration files in the workspace (verified via `git status`).

## 2026-09-24T22:24:04Z

Reverse engineer macOS Spotlight's Applications and Files tabs—documenting indexing pipelines, metadata schemas, categorization, ranking algorithms, and private SPIs using Ghidra and local analysis tools—to produce an actionable technical specification in docs/ for an exact 1:1 Swift implementation.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Reverse Engineer Spotlight Applications Tab
Inspect system frameworks, daemons, and binaries (using Ghidra, otool, nm, and related tools) to uncover the complete application discovery, indexing, and categorization architecture. Document bundle metadata extraction (Info.plist, CFBundleIdentifier, localized names), launch tracking (`CoreDuet`, `KnowledgeStore`, `SpotlightServices`), URL schemes, and indexing lifecycle.

### R2. Reverse Engineer Spotlight Files Tab
Document Spotlight's file search pipeline, including metadata query syntax (`MDQuery` / `SpotlightIndex` / `mds`), fast filename vs content indexing, category classification (Documents, Images, Developer, PDF, etc.), and file exclusion/privacy rules.

### R3. Logic, Ranking, and Frecency Algorithms
Extract and document the exact scoring mathematical formulas and decision trees used by Spotlight: tokenization, prefix/substring/fuzzy matching weights, frecency (frequency + recency decay) calculation, and category tie-breaking rules.

### R4. Private Frameworks, SPIs & Schema Definitions
Document all relevant private frameworks (specifically `SpotlightServices.framework`, `CoreSpotlight.framework`, `Metadata.framework`, and `mds` daemon IPC), detailing class hierarchies, decompiled SPI method signatures, private notification names, and query parameters.

### R5. Swift Architecture & Implementation Specification
Produce a complete architectural specification report saved to `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` structured specifically for a 1:1 Swift implementation, strictly conforming to OmniBlack's Restricted/Private API priority hierarchy.

## Acceptance Criteria

### Technical Completeness & Precision
- [ ] Exact mathematical formulas for query tokenization, fuzzy scoring, and frecency weighting documented.
- [ ] Full taxonomy of Spotlight file categories and their corresponding MIME/UTI/attribute query mappings documented.
- [ ] Decompiled SPI method signatures and call sequences from `SpotlightServices` and `Metadata` frameworks documented with exact parameter types.
- [ ] Architecture diagrams and data flow covering application indexing, file querying, and cache invalidation.
- [ ] Concrete Swift protocol and engine blueprints ready for drop-in implementation adhering to Swift 6 strict concurrency and zero-stub guidelines.
- [ ] Final comprehensive technical report committed to `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`.

## 2026-09-25T05:14:16Z

Reverse engineer and document Spotlight's exact ranking formulas, all empirical scoring constants, and the complete architecture and logic of "The Files Suggestions row", integrating findings into the master specification in docs/spotlight_reverse_engineering.md.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Exact Ranking Formulas & Empirical Scoring Constants
Perform deep binary and assembly analysis across `SpotlightServices.framework` (specifically `SSMixedRankingScoring`, `SSMixedRankingConfig`, `PRSRankingItemRanker`, and `PRSRankingUtilities`) and `CoreSpotlight.framework`. Extract and document:
- The complete table of all scoring constants, weights, decay rates, bonus coefficients, and threshold parameters.
- Apple's exact mathematical scoring formulas for composite score combination, multi-term query evaluation, field-specific penalties, and tie-breaking.
- Disassembled machine instructions (arm64e) validating each formula.

### R2. Reverse Engineer "The Files Suggestions Row"
Reverse engineer the end-to-end subsystem that produces and ranks the "Files Suggestions" row in Spotlight:
- Data sources: How file suggestions are gathered (e.g. `Biome` streams `app.inFocus` / `file.access`, `CoreDuet`, `ProactiveSuggestions`, `corespotlightd` recents index).
- Query triggers & states: Distinguish between zero-query (palette opened without keystrokes) suggestions vs active-query suggestions.
- Ranking & candidate nomination: Algorithms used to rank and prune suggested files (engagement history, recency decay, frequency, file type affinity).
- Private SPIs & data contracts: Identify all involved classes, protocols, XPC messages, and notification triggers (e.g., `SearchUI`, `SpotlightServices`, `CoreSpotlight`).

### R3. Swift 6 Production Blueprint & Verification
Incorporate these reverse-engineered findings and exact formulas into `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md`. Provide a production-ready, strict Swift 6 actor-based engine blueprint (`OmniSpotlightFileSuggestionsEngine`) and an empirical verification probe script validating the SPIs and constants against the live macOS system.

## Acceptance Criteria

### Technical Completeness & Empirical Verification
- [ ] Comprehensive constant table listing every parameter in `SSMixedRankingConfig` with exact empirical values and descriptions.
- [ ] Verbatim mathematical equations for all scoring and ranking pipeline stages matching disassembled assembly.
- [ ] Complete architectural breakdown of the "Files Suggestions row", detailing candidate generation, data feeds, ranking, and display models.
- [ ] Decompiled SPI method signatures and schemas for Files Suggestions.
- [ ] Working Swift 6 implementation blueprint complying with `-strict-concurrency=complete` and zero-stub policy.
- [ ] Master specification updated in `/Users/barut/OmniBlack/docs/spotlight_reverse_engineering.md` and verified with an on-system test probe.

## 2026-09-26T00:18:32Z

Fully reverse engineer the native macOS top status bar architecture—including SkyLight/WindowServer menu bar SPIs, ControlCenter/SystemUIServer Mach and XPC protocols, status item registration, and WidgetKit/ChronoServices/Weather invocation—using Ghidra and system introspection tools, delivering comprehensive reverse-engineering documentation, Swift 6 SPI declarations, and a runnable verification test harness so OmniBlack can completely recreate, own, and enhance the top status bar.

Working directory: /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar
Integrity mode: development

## Requirements

### R1. SkyLight & WindowServer Menu Bar Architecture & SPIs
Disassemble and reverse engineer the underlying WindowServer and SkyLight mechanisms governing the top status bar using Ghidra and binary introspection:
- Identify and document private and restricted CGS/SLS APIs for menu bar ownership, status item registration, and window management (such as `SLSGetMenuBarOwnerPort`, `SLSSetMenuBarOwnerPort`, `CGSMenuBarWindow`, `SLSRegisterStatusItem`, `SLSSetStatusItem*`).
- Document window levels (`kCGStatusWindowLevel`), layout slot reservations, transaction batching (`SLSTransaction`), and compositor boundary properties.
- Map out restricted bootstrap check-in endpoints (e.g., `com.apple.dock.server` or WindowServer equivalents) versus private SkyLight SPIs according to OmniBlack API hierarchy guidelines.

### R2. ControlCenter & Status Item IPC Protocols
Reverse engineer the binary entrypoints, Mach service registrations, and XPC protocols of `ControlCenter.app` (`/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter`) and related status item daemons:
- Disassemble and analyze classes and dispatch handlers using Ghidra and runtime inspection (`_NSStatusBarRegistrationClient`, `NSStatusBarWindow`, Control Center module managers).
- Document Mach service names, XPC interfaces, and message schemas for status item registration, dynamic slot negotiation, spacing, icon rendering, and user event dispatch.
- Specify how an external compositor/manager like OmniBlack can host or emulate the status bar server and manage status items cleanly outside application address spaces.

### R3. WidgetKit, ChronoServices & Weather Widget Invocation
Reverse engineer how Control Center and status bar icons trigger interactive widgets (Weather, Clock, Battery, Notification Center):
- Document the IPC mechanism and entitlements used to query, render, and trigger widgets via `ExtensionKit`, `ChronoServices`, `WidgetRendererView`, or `NotificationCenter`.
- Detail the invocation pipeline: how clicking the Weather status item or widget tile initiates the weather data query and presents the floating surface.

### R4. OmniBlack Clean-Room Implementation Specifications & Test Harness
Synthesize all reverse engineering findings into production-ready specifications and verification code:
- Author accurate Swift 6 SPI declarations (zero stubs, strict concurrency compliant) and C header prototypes.
- Document the architectural blueprint complying with OmniBlack guidelines (external compositor boundary, no in-process swizzling or code injection).
- Implement a runnable standalone Swift 6 verification test harness in the working directory that demonstrates live status item discovery, registration, and widget trigger via the discovered SPIs.

## Acceptance Criteria

### Reverse Engineering & Protocol Documentation
- [ ] Ghidra disassembly and decompilation summaries for key routines in `ControlCenter` and `SkyLight` governing status item registration and layout.
- [ ] Complete MIG / XPC / Mach message schemas and entitlement requirements documented for status item registration and event dispatch.
- [ ] Documented sequence diagrams and protocol flows for ControlCenter and Widget invocation (including ChronoServices / ExtensionKit for Weather).
- [ ] Clean architectural documentation saved in `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar`.

### Code & Verification Deliverables
- [ ] Compiling Swift 6 SPI declarations (`.swiftLanguageMode(.v6)`) with zero warnings and zero stubs.
- [ ] Runnable standalone Swift test harness verifying status item registration, slot positioning, or widget trigger.
- [ ] Conforms strictly to OmniBlack rules (Restricted > Private > Public API priority, external compositor boundary maintained).

## 2026-09-26T03:15:59Z

Fully reverse engineer the macOS WindowManager subsystems (WindowManager.framework, SkyLight.framework, WindowServer, and Dock.app Mach interfaces) using Ghidra, lldb, and binary inspection tools, expanding existing OmniBlack reverse-engineering documentation and producing complete protocol specifications, MIG definitions, and clean-room architectural documentation so OmniBlack can reimplement, own, and enhance native macOS window management.

Working directory: /Users/barut/OmniBlack/docs
Integrity mode: development

## Requirements

### R1. Existing Documentation Audit & Delta Expansion
Audit existing reverse engineering documentation in `docs/` (`docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/macosspacesrev/`, and `docs/COMPONENT_PARITY_MAP.md`). Expand and update these existing documents directly with newly uncovered symbols, structures, and behaviors rather than recreating duplicate files.

### R2. Subsystem Disassembly & Symbol Recovery (WindowManager & SkyLight)
Analyze target macOS binaries (`/System/Library/PrivateFrameworks/WindowManager.framework`, `/System/Library/PrivateFrameworks/SkyLight.framework`, and `/System/Library/CoreServices/Dock.app`), extracting entry points, private SPIs, Objective-C/Swift class hierarchies, Stage Manager internals, and required entitlements (`com.apple.private.*`). Establish a dedicated documentation module for WindowManager.framework (`docs/05_windowmanager/`).

### R3. Mach IPC, MIG Routine & Wire Protocol Specification
Reverse engineer the inter-process communication mechanisms, specifically `com.apple.dock.server` MIG routines, Mach message IDs, message payload structs, port handshakes, and `SLSTransaction` batching protocols that govern window spaces, staging, and surface presentation, expanding `docs/02_mach_ipc/`.

### R4. Compilable Interface Headers & Type Definitions
Produce modular, compilable C headers and Swift bridging definitions for the discovered private/restricted functions, Mach message formats, and data structures in `Sources/OmniBridge/include/` and `docs/` so they can be consumed directly by OmniBlack.

### R5. Clean-Room Architectural Blueprint & Re-implementation Guide
Document the subsystem architecture, component lifecycle, IPC flow diagrams, and error-handling semantics, providing an actionable roadmap for OmniBlack to replicate window management capabilities strictly from an external compositor boundary without application-process injection.

## Acceptance Criteria

### Coverage & Analysis
- [ ] Existing documentation in `docs/01_windowserver` and `docs/02_mach_ipc` is audited and updated with missing symbols, structs, and transaction flows.
- [ ] New comprehensive documentation for `WindowManager.framework` (Stage Manager) is created in `docs/05_windowmanager/`.
- [ ] Analysis covers `WindowManager.framework`, `SkyLight.framework`, and `Dock.app` (`com.apple.dock.server`).
- [ ] MIG routine IDs, Mach message structures, and subsystem entitlements are cataloged with field offsets and types.

### Code & Specification Quality
- [ ] Discovered SPI prototypes and Mach structs are exported into standalone C/Swift interface files (e.g. in `Sources/OmniBridge/include/` or interface headers).
- [ ] Generated C headers compile cleanly without syntax errors (`clang -fsyntax-only`).
- [ ] Generated Swift definitions validate cleanly (`swiftc -typecheck`).

### Architecture & Re-implementation Deliverables
- [ ] Comprehensive architectural guides, sequence diagrams, and transaction lifecycle documentation are integrated into `docs/`.
- [ ] Clean-room implementation instructions conform to OmniBlack's Restricted/Private API priority hierarchy and external compositor boundary.

## 2026-09-26T06:06:36Z

Use a very large team of agents.

Reverse engineer macOS WindowServer, SkyLight (_SLXServer), CARenderServer, and related display/input subsystems using Ghidra, runtime probes, and binary inspection on macOS 26B5091g (ARM64e) to produce an exhaustive, clean-room architectural specification and C interface catalog enabling a 100% standalone compositor and display server replacement in OmniBlack.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Server Architecture & MIG Subsystem Disassembly
Reverse engineer and document the core WindowServer daemon (SkyLight.framework entry point _SLXServer and associated subsystems):
- Decompile and catalog all Mach MIG dispatch tables across subsystems 29000, 30000, 32000, 33000, 34000, and 35000, detailing routine numbers, message structures, request/reply serialization, and audit-token / capability bitchecks (CGXConnection flags).
- Document connection registration, session management (bootstrap_check_in / bootstrap_look_up), and server bootstrap privileges (com.apple.WindowServer.plist service ports).

### R2. Compositor, Surface & Rendering Integration
Reverse engineer the internal scene graph and composition engine:
- Document the private CARenderServer protocol, surface registration, buffer lifecycle management, and IOSurface / GPU shared memory handoff.
- Specify how foreign application surfaces are transformed, clipped, depth-ordered, and obscured without client assistance.
- Detail the frame scheduling, VBlank display link timebase, and presentation commit loop (_XTransactionCommitAsync opcode stream handler in the server).

### R3. Input Pipeline & Focus Targeting
Reverse engineer the server-side event intake and dispatch system:
- Document the intake of raw events from IOHIDEventSystem / backboard.hid-services.
- Map the server-side hit-testing, cursor shape management, pointer warping, event filtering, and window focus tracking (SLSSetMouseFocusWindow, mouse-focus-thief mechanics).
- Document keyboard focus targeting, dead-key translation, secure event input enforcement, and symbolic hotkey handling.

### R4. Native Application Compatibility Contract
Document the protocol and contracts required to host native macOS clients (AppKit, SwiftUI, WebKit/Electron) without resident code injection:
- Specify the client-server lifecycle for window creation (_SLSNewWindow), property configuration, surface attachment, and destruction.
- Document client geometry negotiation, resize request callbacks (_WMClientResizeWindowRequest), and the interaction between client layout and server presentation bounds.

### R5. Display Management & Session Integration
Document display engine and session lifecycle mechanisms:
- Reverse engineer display mode enumeration, resolution/HiDPI scaling, refresh rate negotiation, and multi-monitor topology persistence.
- Document session startup, lock screen shielding (loginwindow coordination, SLSSessionIDSetScreenLockWindowID), logout/user switching, and crash recovery fail-safes.

### R6. Verification Probes & Clean-Room C/MIG Headers
Deliver actionable artifacts in the repository:
- Complete C header declarations (.h) and MIG definitions (.defs) for all reverse-engineered interfaces, ready for integration in Sources/OmniBridge/include.
- Standalone empirical test probes in scripts/probes/ verifying server behavior, message layouts, and return codes against the live system.

## Acceptance Criteria

### Reverse Engineering Completeness
- [ ] Every MIG routine in the core subsystems (29000, 30000, 32000, 34000) has a documented opcode, message payload struct with field offsets, and return error codes.
- [ ] The CARenderServer / surface attachment protocol is fully documented with buffer acquisition, lifecycle state machine, and commit sequences.
- [ ] The server-side hit testing and input dispatch path from IOHIDEvent arrival to client mach port send is mapped end-to-end.
- [ ] The geometry negotiation contract between AppKit (-[NSWindow _confirmSize:force:]) and the server is fully specified with exact call graphs and constraints.

### Documentation & Specification Quality
- [ ] Clean-room architectural documents in docs/ cover all 11 core compositor responsibilities (window authority, layout policy, scene graph, visibility/hit testing, input routing, native compatibility, surface rendering, frame scheduling, display management, desktop shell, session lifecycle).
- [ ] All C headers compile cleanly under clang -fsyntax-only with strict type definitions matching ARM64e ABI.

### Empirical Validation
- [ ] Probes in scripts/probes/ execute against live macOS subsystems to prove message validity and privilege requirements without crashing active user sessions.
- [ ] A master index ties each documented component directly to its corresponding Ghidra decompilation notes and live probe verification results.

## 2026-09-27T18:23:07Z

Reverse engineer macOS Stage Manager and Mission Control subsystems across Dock.app, WindowManager.framework, WindowManagement.framework, and SkyLight.framework using Ghidra and binary analysis tools, producing comprehensive technical documentation, SPI signatures, Mach IPC protocols, and internal state machine specifications reconciled directly into `docs/03_mission_control/` and `docs/05_windowmanager/`.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Stage Manager Reverse Engineering & Deep Documentation
- Reverse engineer Stage Manager internals within `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`, `/System/Library/PrivateFrameworks/WindowManager.framework`, and related frameworks using Ghidra, class dumps, and symbol analysis.
- Document the end-to-end spatial layout model, inactive strip management, window grouping and staging state machines, thumbnail pile generation/projection, auto-hide thresholds, and safe area strut negotiation.
- Document all Mach IPC interactions, notification center bindings, and CGS/SLS window ordering transactions involved in staging and group switching.

### R2. Mission Control & Expose Reverse Engineering & Deep Documentation
- Reverse engineer Mission Control, Spaces, and Expose subsystems within `Dock.app` (`WVExpose`, `FluidGestureController`), `WindowManager.framework` (`ExposeCoordinator`), and `SkyLight.framework`.
- Document the complete gesture ingestion pipeline, non-interactive vs. interactive tracking dynamics, damped harmonic oscillator physics, boundary rubber-banding, velocity handoff ($C^0/C^1$ continuity), and Spaces bar transition mechanics.
- Identify and document private CGS/SLS APIs, Mach message IDs (including `com.apple.dock.server` MIG routines), and display transition transactions.

### R3. Header Reconstruction & Documentation Reconcilement
- Reconcile, audit, and deepen the existing files in `docs/03_mission_control/` and `docs/05_windowmanager/`, eliminating speculative placeholders and replacing them with verified ground-truth data.
- Produce reconstructed private Objective-C/Swift interfaces, C function prototypes, and Mach message structures for all identified SPIs.
- Provide Ghidra decompilation notes, key algorithm flowcharts/state charts, and cross-reference tables between symbols and binary offsets.

## Acceptance Criteria

### Ground-Truth Binary Symbol Verification
- [ ] Every documented Objective-C class, Swift type, selector, CGS/SLS function, and Mach message ID is verified against macOS system binaries (`Dock.app`, `WindowManager.framework`, `SkyLight.framework`, or dyld shared cache) via `nm`, `otool`, `jtool2`, or Ghidra.
- [ ] Binary paths, frameworks, and architecture targets (arm64/arm64e) are documented for all analyzed routines.

### Technical Completeness & Precision
- [ ] `docs/05_windowmanager/04_STAGE_MANAGER_INTERNALS.md` and related documents in `docs/05_windowmanager/` cover the complete Stage Manager state transitions, staging algorithms, strip placement logic, and IPC protocols.
- [ ] `docs/03_mission_control/SPECIFICATION.md` and related documents in `docs/03_mission_control/` cover the complete Mission Control event pipeline, spring constants, gesture progression formulas, and Mach message dispatch IDs.
- [ ] Reconstructed SPI headers and data structures use exact argument types, calling conventions, and return types.

### Documentation Quality & Guideline Compliance
- [ ] All documentation strictly adheres to OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API) and External Compositor Boundary principles.
- [ ] All Markdown files are syntactically valid, with structured diagrams, tables, and zero unverified placeholders.

## 2026-09-27T19:16:43Z

CRITICAL INSTRUCTION FROM USER: Stop all testing, live window/compositor probing, and test execution immediately. Do NOT run any live probes, do NOT run swift test, and do NOT interact with WindowServer or live windows. Wrap up and conclude immediately based on the already written documentation in docs/03_mission_control and docs/05_windowmanager.



