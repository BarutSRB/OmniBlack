# Task Assignment: teamwork_preview_challenger_m6_r3_2

## Mission
Empirically challenge parallel test determinism and memory safety under AddressSanitizer.

## Authoritative Inputs
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md` (worker handoff)

## Verification Instructions
1. Run 10 consecutive iterations of full parallel test suite:
   `swift test --parallel`
   Verify all 10 iterations pass with 245/245 tests in 19 suites (100% pass rate).
2. Run AddressSanitizer suite:
   `swift test --sanitize=address`
   Verify 245/245 tests pass with 0 buffer overflows, 0 use-after-free, 0 memory leaks.
3. Test stock shell compatibility on macOS /bin/sh:
   `/bin/sh ./scripts/build_and_sign.sh --dry-run`
   Verify 0 syntax errors and clean execution under stock POSIX shell.
4. Deliver your challenge report and verdict (CONFIRMED or REJECTED) in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r3_2/handoff.md`.

## 2026-09-18T13:58:23Z

<USER_REQUEST>
You are teamwork_preview_challenger_m6_r3_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r3_2/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r3_2/DISPATCH.md
Read the worker's handoff report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md

Your Mission — Milestone 6 Iteration 3 Challenge (10-Run Parallel Suite, ASan & Stock Shell):
1. Execute 10 consecutive iterations of full parallel tests:
   swift test --parallel
   Verify all 10 iterations pass with 245/245 tests in 19 suites (100% pass rate).
2. Execute AddressSanitizer suite:
   swift test --sanitize=address
   Verify 245/245 tests pass with 0 memory violations, 0 buffer overflows, 0 leaks.
3. Test stock shell compatibility on macOS /bin/sh:
   /bin/sh ./scripts/build_and_sign.sh --dry-run
   Verify 0 syntax errors and clean execution under stock POSIX shell.
4. Deliver your challenge report and verdict (CONFIRMED or REJECTED) in:
   /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r3_2/handoff.md.
Then send a message to parent with the verdict and report path.
</USER_REQUEST>
