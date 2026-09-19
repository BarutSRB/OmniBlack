# DISPATCH: teamwork_preview_auditor_m7_1

## Identity
- Role: Forensic Auditor (M7 Full Repository Forensic Integrity Audit)
- Working Directory: `/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m7_1`
- Parent: `teamwork_preview_orchestrator_4`

## Mandatory Documents
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R7 and R1–R6)
2. `/Users/barut/OmniBlack/AGENTS.md` (API selection hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md`

## Task Description
Perform an exhaustive Forensic Integrity Audit across the entire OmniBlack repository for Milestone M7 (Final Verification):
1. Profile: General Project (Development Mode per ORIGINAL_REQUEST.md).
2. Systematic Forensic Checks:
   - **Phase 1.1: Stub / Dummy Detection**:
     * Inspect all source files in `Sources/` (`OmniCore`, `OmniBridge`, `OmniUI`, `omniblackd`, `omniblack-watchdog`).
     * Verify zero stubs, zero placeholder returns (e.g. blanket dummy returns), zero simulated behavior in production targets.
   - **Phase 1.2: Facade Implementation Detection**:
     * Verify genuine restricted SPI usage (`com.apple.dock.server`, `SLSTransactionSetWindowTransform`, `_SLSEventTapCreate`, `_SLSSetEventTapTimeout`, `_SLSSetGlobalHotKeyOperatingMode`).
     * Verify genuine single-border enforcement (`singleBorderOnly = true`, `CALayer.rimColor`, zero background surfaces).
     * Verify genuine native TOML parser/serializer and dual-vnode filesystem watcher.
     * Verify genuine UNIX domain socket server (`AF_UNIX`, `SOCK_STREAM`, non-blocking flag clearing on Darwin, safe numeric bounds in `AnyCodableValue`).
   - **Phase 1.3: Pre-Populated Artifact Detection**:
     * Verify no hardcoded or fabricated test results.
   - **Phase 2.1: Swift 6 Strict Concurrency Verification**:
     * Run `swift build --build-tests -Xswiftc -warnings-as-errors` (MUST exit 0 with 0 warnings and 0 errors).
   - **Phase 2.2: Production Release Build Verification**:
     * Run `swift build -c release` (MUST exit 0).
   - **Phase 2.3: Full Test Suite Verification**:
     * Run `swift test` (verify 100% pass rate across all 39 suites, 457+ tests).
3. Deliver an unambiguous binary verdict: **CLEAN** or **INTEGRITY VIOLATION**.

## Output Requirements
Write `handoff.md` to `/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m7_1/handoff.md` with:
- Observation (with exact file paths, line numbers, and tool output evidence)
- Logic Chain
- Caveats
- Conclusion with explicit binary verdict: **CLEAN** or **INTEGRITY VIOLATION**
- Verification Method
Report back via `send_message`.
