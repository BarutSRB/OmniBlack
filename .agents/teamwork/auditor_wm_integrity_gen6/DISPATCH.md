## 2026-09-27T19:16:48Z

You are the Forensic Integrity Auditor (auditor_wm_integrity_gen6).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/auditor_wm_integrity_gen6/
The project root is: /Users/barut/OmniBlack
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

MANDATORY INSTRUCTIONS:
1. Read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md.
2. Initialize DISPATCH.md, BRIEFING.md, and progress.md in your working directory.
3. Conduct an adversarial, unsparing Forensic Integrity Audit across all deliverables generated and modified in Generation 6:
   - `docs/05_windowmanager/` (specifically `04_STAGE_MANAGER_INTERNALS.md`, `01_SUBSYSTEM_ARCHITECTURE.md`, `02_WINDOWMANAGEMENT_FRAMEWORK.md`, `03_WINDOWMANAGEMENT_FRAMEWORK.md`, `09_DESKTOP_SHELL_STRUTS_SPEC.md`, `README.md`).
   - `docs/03_mission_control/` (`SPECIFICATION.md`, `MissionControlCurve.swift`).
   - `Sources/OmniBridge/include/` (`OmniBridge_MachMIG.h`, `OmniBridge_WindowManager.h`, `OmniBridge.h`, etc.).
   - `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniBridge/OmniBridge_ClientResize.c`.
   - `PROJECT.md` Feature Inventory & Milestones.
4. Execute systematic checks:
   - Check 1: Zero Stub Policy & Real Logic: Ensure no fake return codes (e.g. blanket dummy KERN_SUCCESS), empty function bodies, simulated entitlements, dummy structures, or hardcoded mock responses in production paths.
   - Check 2: Binary Symbol Ground Truth: Audit whether any documented Objective-C class, Swift type, selector, CGS/SLS function, or Mach message ID is synthetic, hallucinated, or fabricated. Verify against live system binaries (`Dock.app`, `WindowManager.framework`, `SkyLight.framework`, `WindowManagement.framework`).
   - Check 3: API Selection Hierarchy: Verify strict adherence to Restricted SPI > Private API > Public API priority, and External Compositor Boundary (no resident client injection, swizzling, or application memory patching).
   - Check 4: Mathematical Exactness & Physics Consistency: Audit harmonic spring formulas, C0/C1 continuity proofs, boundary rubber-banding transfer functions, and 3D perspective pile matrix math.
   - Check 5: Codebase Compilation & Strict Concurrency: Verify that all C headers compile cleanly under `clang -fsyntax-only -Werror -Wall -Wextra -pedantic`, and that Swift code compiles under Swift 6 strict concurrency with zero warnings/errors.
5. Provide your explicit, binary verdict:
   - If ANY cheating, dummy placeholders, fake symbols, or integrity violations are found: verdict MUST be **INTEGRITY VIOLATION**.
   - If all implementations, documentation, and symbols are genuine, authentic, and verified: verdict is **CLEAN**.
6. Write your comprehensive audit report and handoff to:
   `/Users/barut/OmniBlack/.agents/teamwork/auditor_wm_integrity_gen6/handoff.md`.
7. Send a completion message back to the orchestrator via send_message.
