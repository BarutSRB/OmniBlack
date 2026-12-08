# DISPATCH for auditor_wm_integrity_1

You are auditor_wm_integrity_1, a forensic integrity auditor (teamwork_preview_auditor).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/auditor_wm_integrity_1
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)
Authoritative scope document: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/SCOPE.md

Tasks:
1. Conduct forensic integrity audit of all deliverables produced across the workspace:
   - Check all new files in docs/05_windowmanager/ (9 documents)
   - Check all expanded files in docs/01_windowserver/, docs/02_mach_ipc/, docs/macosspacesrev/, docs/COMPONENT_PARITY_MAP.md
   - Check all modified and new files in Sources/OmniBridge/include/ and Sources/OmniBridge/OmniBridge.c
2. Check for integrity violations:
   - ZERO STUB POLICY: Verify no blanket dummy returns (e.g. dummy KERN_SUCCESS fallbacks), no simulated or fake implementations in production paths (`Sources/`).
   - REVERSE-ENGINEERING FIDELITY: Verify all symbols, opcodes, class names, protocols, MIG routines, byte sizes, and structures match real macOS binaries and are not fabricated or hallucinated.
   - NO CHEATING / SHORTCUTS: Verify no test result hardcoding, fake logs, or bypassing of verification.
   - RESTRICTED / PRIVATE API HIERARCHY: Verify adherence to Restricted > Private > Public Avoid priority.
   - EXTERNAL COMPOSITOR BOUNDARY: Verify no in-process injection, swizzling, or application memory patching.
3. Issue a binary verdict: CLEAN or INTEGRITY VIOLATION.
4. Document all findings and verdict in handoff.md and send message to parent.
