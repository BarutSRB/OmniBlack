# Task Assignment: reviewer_m4_1

## Identity
- Archetype: teamwork_preview_reviewer
- Role: Live Window Manager & Filter Reviewer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1/
- Project Root: /Users/barut/OmniBlack

## Authoritative User Request & Worker Handoff
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md`

## Review Mission
Objectively review and adversarially analyze Milestone 4 (Requirement R1: Live Window Management & Filtering):
1. Inspect `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/DwindleTree.swift`, `Sources/OmniCore/DwindleNode.swift`, and `Tests/OmniCoreTests/WindowFilteringMatrixTests.swift`.
2. Verify correctness and completeness of the 6-layer filter:
   - Layer 1: Window layer == 0.
   - Layer 2: Self-PID exclusion (`ownerPID != getpid()`).
   - Layer 3: 12-daemon blacklist.
   - Layer 4: Geometry & alpha sanity (`w >= 100`, `h >= 100`, `alpha >= 0.1`).
   - Layer 5: Bundle ID floating rules.
   - Layer 6: AXSubrole inspection (dialogs / sheets -> floating).
3. Verify Quartz display coordinate correctness: top-left origin preserved without invalid Cocoa y-inversion.
4. Verify `DwindleTree.swift` and `DwindleNode.swift` iterative solving: does `solveIterative` properly prevent stack overflow? Are binary tree operations robust?
5. Run verification commands: `swift build`, `swift build -c release`, `swift test`, `swift test --sanitize=address`.
6. Deliver a clear verdict (APPROVE or REQUEST_CHANGES) with full evidence in `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1/handoff.md`.
Then send a message to parent with the verdict and summary.

## 2026-09-18T12:29:01Z
User Request received for Milestone 4 review.

## 2026-09-19T03:21:51Z
You are teamwork_preview_reviewer_m4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R4), AGENTS.md, and the Worker's handoff report at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m4/handoff.md.

Review the OmniBridge SkyLight SPI implementation for Milestone M4:
1. Review Sources/OmniBridge/OmniBridge.c and Sources/OmniBridge/include/OmniBridge.h:
   - Verify separated typedefs for fn_SLSEventTapCreate (7 arguments) vs fn_SLEventTapCreate (6 arguments).
   - Verify OmniBridge_CreateEventTap 3-tier fallback logic (7-arg -> 6-arg -> public CGEventTapCreate) and ensure no argument shifts.
   - Verify OmniBridge_ResolveSkyLightSymbol leading underscore stripping for standard POSIX dlsym compliance.
   - Verify OmniBridge_SetEventTapTimeout invokes _SLSSetEventTapTimeout with double timeoutSeconds in d0 register.
   - Verify OmniBridge_SetGlobalHotKeyOperatingMode dispatches _SLSSetGlobalHotKeyOperatingMode(cid, mode).
2. Run verification commands:
   - swift test --filter SkyLightHotkeyEngineTests
   - swift build --build-tests -Xswiftc -warnings-as-errors
   - swift build -c release
3. Write your handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1/handoff.md with an explicit verdict: APPROVE or REQUEST_CHANGES, and report back via send_message.


