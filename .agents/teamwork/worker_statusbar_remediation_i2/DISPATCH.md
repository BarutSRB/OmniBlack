# Task Assignment: Remediation Worker (Iteration 2)

## Mission
Apply surgical, verified remediations to the Status Bar code deliverables in `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/` to resolve all 6 ABI/signature findings from Reviewer 2 and all 5 algorithmic/concurrency findings from Challenger 2.

## Authoritative User Request
Path: `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md` (read this file first!)

## Reports to Address
- Reviewer 2 Handoff: `/Users/barut/OmniBlack/.agents/teamwork/reviewer_statusbar_code_concurrency/handoff.md`
- Challenger 2 Handoff: `/Users/barut/OmniBlack/.agents/teamwork/challenger_statusbar_stress_api/handoff.md`

## Files You Own Exclusively
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/SkyLight_StatusBar_SPI.h`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarTestHarness.swift`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/01_skylight_menubar_architecture.md`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/04_omniblack_cleanroom_blueprint.md`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/README.md`

## Specific Defect Remediation Instructions

### 1. Symbol Fix: Replace `CGSSetWindowOrigin` with `SLSMoveWindow`
In `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift`:
Replace the non-existent `CGSSetWindowOrigin` with `SLSMoveWindow`:
```c
CGSError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *point);
```
In Swift:
```swift
@_silgen_name("SLSMoveWindow")
public func SLSMoveWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ point: UnsafePointer<CGPoint>
) -> CGSError
```

### 2. ABI Fix: `SLSSystemStatusBarGetCurrentNavigationWindow`
In `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift`:
Takes only `(cid)` and returns `CGSWindowID` directly in `w0`:
```c
CGSWindowID SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid);
```
In Swift:
```swift
@_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow")
public func SLSSystemStatusBarGetCurrentNavigationWindow(
    _ cid: CGSConnectionID
) -> CGSWindowID
```

### 3. ABI Fix: `SLSSystemStatusBarGetWindowPreferredPosition`
In `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift`:
Writes 4-byte `Float` to `outPos`, not a 16-byte `CGPoint`:
```c
CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, float *outPos);
```
In Swift:
```swift
@_silgen_name("SLSSystemStatusBarGetWindowPreferredPosition")
public func SLSSystemStatusBarGetWindowPreferredPosition(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ outPos: UnsafeMutablePointer<Float>
) -> CGSError
```

### 4. ABI Fix: `SLSTransactionSystemStatusBarSetDropPriority`
In `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift`:
Drop priority is passed as `Float` in floating point register `s0`:
```c
void SLSTransactionSystemStatusBarSetDropPriority(SLSTransactionRef transaction, CGSWindowID wid, float dropPriority);
```
In Swift:
```swift
@_silgen_name("SLSTransactionSystemStatusBarSetDropPriority")
public func SLSTransactionSystemStatusBarSetDropPriority(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ dropPriority: Float
)
```

### 5. ABI Fix: Drag State SPIs
In `SkyLight_StatusBar_SPI.h` and `StatusBarSPI.swift`:
Return scalar values directly in `x0`:
```c
int32_t SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid);
bool SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid);
```
Add corresponding Swift declarations.

### 6. Algorithmic Fix: Strict Weak Ordering & Priority Inversion in `OmniSlotArbiterEngineActor.computeLayout`
Implement a strictly transitive sort:
1. System items (`systemInsertOrder >= 0`) sort before third-party items (`systemInsertOrder < 0`).
2. If both are system items: sort by `systemInsertOrder` ascending, tie-break by `id.uuidString`.
3. If both are third-party:
   - Items with `preferredPosition > 0` sort before items with `preferredPosition <= 0`.
   - If both have preferred position: sort by `preferredPosition` ascending.
   - If neither has preferred position: sort by `priority` ascending.
   - Tie-break deterministically by `id.uuidString`.

### 7. Algorithmic Fix: Notch Clearance & Bay Partitioning
When calculating slot frames marching right to left (decreasing `currentX`):
If `hasNotch`:
When `currentX - item.length < (notchBounds.maxX + notchBuffer)` and `currentX > (notchBounds.minX - notchBuffer)`:
Jump `currentX = notchBounds.minX - notchBuffer`.

### 8. Algorithmic Fix: Screen Width Overflow & Negative Coordinates
When `currentX - item.length < leadingMargin`:
Do NOT produce negative coordinates.
If `item.neverClip`: clamp frame origin X to `leadingMargin`.
If not `item.neverClip`: mark `isClipped = true` and `frame = .zero`.

### 9. Concurrency Fix: Registry Desynchronization
In `OmniStatusItemRegistryActor`:
In `register(item:)`: remove old `windowID` from `windowToIDMap` if `items[item.id]` already exists.
In `updateWindowID(id:newWindowID:)`: properly clean up old `windowID` mapping before setting new one.
In `unregister(id:)`: clean up both `items` and `windowToIDMap`.

### 10. Verification Requirements
- Compile `SkyLight_StatusBar_SPI.h` with `clang -fsyntax-only -Wall -Wextra`.
- Compile `StatusBarSPI.swift` with `swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library`.
- Compile and run `StatusBarTestHarness.swift` confirming all tests pass with exit code 0.
- Ensure zero stubs, zero regressions, and strict Swift 6 concurrency throughout.

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

When finished, write your handoff report to `/Users/barut/OmniBlack/.agents/teamwork/worker_statusbar_remediation_i2/handoff.md` and notify parent.

## 2026-09-25T20:45:48Z
You are the Remediation Worker for Iteration 2 (identity: worker_statusbar_remediation_i2).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_statusbar_remediation_i2
Read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md and /Users/barut/OmniBlack/.agents/teamwork/worker_statusbar_remediation_i2/DISPATCH.md before starting work.

