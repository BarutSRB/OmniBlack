# DISPATCH — 2026-09-18T11:58:00Z

## Target
`teamwork_preview_challenger_m3_2`

## Objective
Empirically stress-test dead-name Mach port deallocation and kernel port table leak resistance:
1. Run 100-cycle rapid dead-name notification creation and recovery stress test under AddressSanitizer.
2. Verify that Darwin kernel port names transition to `KERN_INVALID_NAME` (`mach_port_type` returns `KERN_INVALID_NAME`).
3. Verify zero Mach port leaks and zero memory leaks under AddressSanitizer.
Deliver empirical confirmation in `handoff.md`.
