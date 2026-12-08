## 2026-09-26T03:17:24Z

<USER_REQUEST>
You are the Project Orchestrator for OmniBlack.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/
Your authoritative task request is recorded at: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under the header ## 2026-09-26T03:15:59Z).

Task Summary:
Fully reverse engineer the macOS WindowManager subsystems (WindowManager.framework, SkyLight.framework, WindowServer, and Dock.app Mach interfaces) using Ghidra, lldb, and binary inspection tools, expanding existing OmniBlack reverse-engineering documentation and producing complete protocol specifications, MIG definitions, and clean-room architectural documentation so OmniBlack can reimplement, own, and enhance native macOS window management.

Key Requirements:
- R1. Existing Documentation Audit & Delta Expansion: Audit existing docs in docs/ (docs/01_windowserver/, docs/02_mach_ipc/, docs/macosspacesrev/, and docs/COMPONENT_PARITY_MAP.md) and expand/update them directly with newly uncovered symbols, structures, and behaviors rather than recreating duplicate files.
- R2. Subsystem Disassembly & Symbol Recovery: Analyze target macOS binaries (/System/Library/PrivateFrameworks/WindowManager.framework, /System/Library/PrivateFrameworks/SkyLight.framework, /System/Library/CoreServices/Dock.app), extracting entry points, private SPIs, Objective-C/Swift class hierarchies, Stage Manager internals, and required entitlements. Establish a dedicated documentation module in docs/05_windowmanager/.
- R3. Mach IPC, MIG Routine & Wire Protocol Specification: Reverse engineer com.apple.dock.server MIG routines, Mach message IDs, message payload structs, port handshakes, and SLSTransaction batching protocols in docs/02_mach_ipc/.
- R4. Compilable Interface Headers & Type Definitions: Produce modular, compilable C headers and Swift bridging definitions for discovered private/restricted functions, Mach message formats, and data structures in Sources/OmniBridge/include/ and docs/ (verify with clang -fsyntax-only and swiftc -typecheck).
- R5. Clean-Room Architectural Blueprint & Re-implementation Guide: Document subsystem architecture, component lifecycle, IPC flow diagrams, and error-handling semantics conforming to OmniBlack's Restricted/Private API priority hierarchy and external compositor boundary.

Maintain your progress in progress.md and BRIEFING.md in your working directory. When complete, provide your handoff report and notify the sentinel.
</USER_REQUEST>
