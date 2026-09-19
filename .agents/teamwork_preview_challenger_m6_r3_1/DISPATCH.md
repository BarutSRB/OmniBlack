# Task Assignment: teamwork_preview_challenger_m6_r3_1

## Mission
Empirically challenge and stress-test the kernel `EXC_GUARD AST` fix using the 20-iteration dual-suite stress harness and Darwin kernel log verification.

## Authoritative Inputs
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md` (worker handoff)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_3/stress_harness_blueprint.md`

## Verification Instructions
1. Run the 20-iteration dual-suite stress harness:
   Execute 20 iterations of:
   `swift test --filter "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"`
   Verify that all 20 iterations pass with exit code 0 (zero crashes, zero SIGKILL, zero timeouts).
2. Inspect Darwin kernel telemetry logs:
   Run `/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 10m`
   Confirm zero `EXC_GUARD AST: type=0x1 flavor=0x200` entries for `swiftpm-testing-helper`.
3. Deliver your challenge report and verdict (CONFIRMED or REJECTED) in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r3_1/handoff.md`.
Then send a message to parent with the verdict and report path.
