# Changes Report - Worker 2 (teamwork_preview_worker_14_2)

## Overview
Realigned `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` to match the `.relativeToFrame` default semantics for `WindowVisualTransform.restingTransform`, explicitly passing `semantics: .absolute` for the absolute semantics test and adding verification for default / `.relativeToFrame` behavior.

## Scope Compliance
- Files modified: `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`
- Sizing / Zero-AX (#3) files (`Sources/OmniBridge/OmniBridge_ClientResize.*`, `Sources/OmniBridge/ClientResizeBridge.swift`, `Sources/OmniCore/ClientResizePipeline.swift`) were untouched.
- External compositor boundary preserved; no AX mutations introduced.

## Specific Changes

### `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`
- **Location**: `testTransactionSetTransform_HardwareDownscaleAndRestingTransform()` (lines 286-312)
- **Change**:
  1. Updated the call to `WindowVisualTransform.restingTransform(forPhysicalRect: targetTile, physicalSize: physSize)` to explicitly pass `semantics: .absolute`:
     ```swift
     let restingTx = WindowVisualTransform.restingTransform(
         forPhysicalRect: targetTile,
         physicalSize: physSize,
         semantics: .absolute
     )
     #expect(restingTx.tx == -600.0)
     #expect(restingTx.ty == -400.0)
     #expect(abs(restingTx.a - 2.0) < 1e-6)
     ```
  2. Added verification under default / `.relativeToFrame` semantics:
     - When `physicalSize != tileSize` (`physSize` 1600x1200 vs `targetTile` 800x600), verifies that resting transform evaluates to hardware downscale without translation:
       ```swift
       let defaultRelativeDownscaleTx = WindowVisualTransform.restingTransform(
           forPhysicalRect: targetTile,
           physicalSize: physSize
       )
       #expect(defaultRelativeDownscaleTx.tx == 0.0)
       #expect(defaultRelativeDownscaleTx.ty == 0.0)
       #expect(abs(defaultRelativeDownscaleTx.a - 0.5) < 1e-6)
       #expect(abs(defaultRelativeDownscaleTx.d - 0.5) < 1e-6)
       ```
     - When `physicalSize == nil` or matches tile size (standard window), verifies that resting transform evaluates strictly to `.identity`:
       ```swift
       let defaultRelativeIdentityTx = WindowVisualTransform.restingTransform(
           forPhysicalRect: targetTile
       )
       #expect(defaultRelativeIdentityTx == .identity)
       ```

## Verification Results
- `swift test --filter RestrictedSPIParityTests`:
  21/21 tests passed (100% pass rate).
- `swift build`: Passed cleanly with zero errors/warnings.
- `swift build -c release`: Running.
