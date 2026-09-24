## 2026-09-23T17:40:11Z
You are teamwork_preview_worker_15_m3.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m3.

## Mandatory Reading & Warning
- ORIGINAL_REQUEST.md: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (Read the latest request under ## 2026-09-23T14:00:09Z)
- Survey Report 2: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_2/survey_report.md (R5 Display Persistence & Arrangement)
- Survey Report 3: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_3/survey_report.md (R7 Shell Surfaces & Exclusive Struts)
- PROJECT.md: /Users/barut/OmniBlack/PROJECT.md
- AGENTS.md: /Users/barut/OmniBlack/AGENTS.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Objective: Implement R5 (Multi-Monitor Persistence & Arrangement) and R7 (Shell Surfaces, Exclusive Struts & Layer Abstraction)
1. **R5. Multi-Monitor Display Persistence & Arrangement**:
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
     - Fix `OmniBridge_CopyDisplayUUID` signature to `(CGDirectDisplayID did, CFUUIDRef *outUUID) -> CGError`.
     - Bind `SLSCopyDisplayInfoDictionary(CGDirectDisplayID did) -> CFDictionaryRef`.
     - Bind `SLSBeginDisplayConfiguration(CGSDisplayConfigRef *outConfig) -> CGError`.
     - Bind `SLSConfigureDisplayOrigin(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y) -> CGError`.
     - Bind `SLSCompleteDisplayConfiguration(CGSDisplayConfigRef config, CGConfigureOption option) -> CGError` (MIG 33009).
     - Bind `SLSCancelDisplayConfiguration(CGSDisplayConfigRef config) -> CGError`.
     - Bind `SLRestorePermanentDisplayConfiguration(void) -> CGError`.
   - In `Sources/OmniCore/DisplayConfigurationManager.swift`:
     - Implement `DisplayIdentity: Hashable, Codable, Sendable` (`uuid`, `vendorID`, `productID`, `serialNumber`, `modelName`, `pixelWidth`, `pixelHeight`).
     - Implement `DisplayArrangementEntry: Codable, Sendable` (`identity`, `origin: CGPoint`).
     - Implement profile persistence (saving and loading display layouts keyed by set of hardware keys).
     - Implement `arrangeDisplays(_ arrangements: [CGDirectDisplayID: CGPoint], permanent: Bool) -> Bool` using the restricted SkyLight configuration pipeline.
     - Hook display reconfiguration callback / `didChangeScreenParametersNotification` to reapply saved layout matching reconnected monitor identities.
2. **R7. Shell Surfaces, Exclusive Struts & Layer Abstraction**:
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
     - Bind `SLSGetDisplayMenubarHeight(CGDirectDisplayID did) -> CGFloat` (replacing hardcoded 25.0pt).
     - Bind `SLSSetDockRectWithReason(int32_t cid, CGRect rect, int32_t reason) -> CGError` (MIG 30246).
   - In `Sources/OmniCore/LayerShellManager.swift`:
     - Implement `ExclusiveStruts: Hashable, Sendable` (`top: CGFloat`, `bottom: CGFloat`, `left: CGFloat`, `right: CGFloat`).
     - Provide `usableArea(for: CGRect, withStruts: ExclusiveStruts) -> CGRect`.
     - Provide `publishReservedScreenArea(displayBounds: CGRect, struts: ExclusiveStruts, cid: CGSConnectionID)`.
   - In `Sources/OmniCore/LiveWindowManager.swift` and `Sources/OmniCore/NiriLayoutEngine.swift`:
     - Replace hardcoded `25.0` menubar height with dynamic `OmniBridge_GetDisplayMenubarHeight(did)` with fallback.
     - Integrate `LayerShellManager` struts into usable tiling area calculation.
3. **Tests & Verification**:
   - Write comprehensive tests in `Tests/OmniCoreTests/DisplayArrangementAndStrutsTests.swift`.
   - Verify `swift build`, `swift build -c release`, and `swift test` succeed with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

## Write Ownership
- `Sources/OmniBridge/include/OmniBridge.h`
- `Sources/OmniBridge/OmniBridge.c`
- `Sources/OmniCore/DisplayConfigurationManager.swift`
- `Sources/OmniCore/LayerShellManager.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/OmniCore/NiriLayoutEngine.swift`
- `Tests/OmniCoreTests/DisplayArrangementAndStrutsTests.swift`

## Deliverables
- Deliver your report and test outputs to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m3/handoff.md`.
- Send a completion message when finished.
