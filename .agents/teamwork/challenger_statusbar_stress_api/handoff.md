# Adversarial Challenge Report: Swift 6 Status Bar Actors Stress Testing

**Verdict**: **REJECT**  
**Author**: Challenger 2 (`challenger_statusbar_stress_api`)  
**Date**: 2026-09-26T00:43:00Z  
**Target File**: `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`  
**Test Scripts**: `/tmp/stress_actors.swift`, `/tmp/stress_status_bar_actors.swift`  
**Environment**: Darwin 27.2.0 (macOS 27.2 Apple Silicon arm64e), Apple Swift version 6.4 (swiftlang-6.4.0.23.5 clang-2100.3.23.3)

---

## 1. Observation

Adversarial stress testing was conducted against `OmniStatusItemRegistryActor` (lines 446–475) and `OmniSlotArbiterEngineActor` (lines 478–553) declared in `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`.

### 1.1 Compilation Command & Tool Results
The test harness `/tmp/stress_actors.swift` was compiled directly against `StatusBarSPI.swift` using Swift 6 strict concurrency:
```bash
swiftc -swift-version 6 -strict-concurrency=complete \
  /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
  /tmp/stress_actors.swift -o /tmp/stress_actors
```
**Compilation Result**: Exited with code `0`. Zero warnings, zero concurrency errors (`-strict-concurrency=complete` passed cleanly).

### 1.2 Execution Command & Verbatim Output
```bash
/tmp/stress_actors
```
**Verbatim Output**:
```
================================================================================
OMNIBLACK STATUS BAR ACTORS EMPIRICAL STRESS HARNESS
Swift Version: 6 Strict Concurrency (-strict-concurrency=complete)
================================================================================

>>> Running Test 1: 100 Concurrent Asynchronous Tasks via TaskGroup...
>>> Running Test 2: Registry State Inconsistencies on Duplicates & Updates...
>>> Running Test 3: Boundary Widths (Negative, Zero, Infinite, NaN)...
>>> Running Test 4: Priority Edge Cases, System Inversion, and Strict Weak Ordering...
>>> Running Test 5: Notch Clearance and Collision with [1140, 1420]...
>>> Running Test 6: Screen Width Overflowing across 1920, 2560, 3840...

================================================================================
STRESS TEST SUMMARY
================================================================================
[PASS] 100 Concurrent Tasks via TaskGroup
       Tasks: 100, Ops per task: 20.
       Elapsed time: 0.005350833 seconds.
       Final registry item count: 1500, allItems count: 1500.
       Count consistency: OK.
       WindowID reverse-lookup consistency: OK.
       Actor isolation preserved with zero data races.
[FAIL] Registry Duplicate & WindowID Mapping Integrity
       Ghost lookup: querying old window ID 501 returned record with window ID 502 (internal map desync).
       Premature mapping destruction: unregistering item 3 purged windowToIDMap[777], breaking lookup for item 4 which is still registered.
[FAIL] Boundary Widths Sanitization
       Negative width was not sanitized to 28.0 (got 15.0)
       Infinite width was not guarded: slot frame origin=-inf, width=inf
       Infinite width was not guarded: slot frame origin=-inf, width=40.0
[FAIL] Priority & Strict Weak Ordering Validation
       CRITICAL: Sorting predicate violates Strict Weak Ordering (transitivity cycle detected: A < B is true, B < C is true, C < A is true).
       Priority Inversion: Third-party item (priority 100) took precedence over system item (systemInsertOrder: 0, priority 1000). System item was pushed left (1840.0 < 1878.0).
[FAIL] Notch Clearance [1140, 1420] Enforcement
       neverClip Violation: Item 2024 with neverClip=true intersects notch [1140, 1420] at frame (1306.0, 0.0, 40.0, 30.0) and was marked isClipped=false. Item is physically hidden under MacBook notch cutout!
       Blind Notch Marching: Arbiter allocated 5 slot frames inside the physical notch cutout instead of jumping currentX to the left side of the notch (notch.origin.x - safetyGap).
[FAIL] Screen Width Overflow & Leading Margin Enforcement
       Screen width 1920px: 73 overflowing items assigned negative X coordinates (down to -2884.0) but marked isClipped=false!
       Screen width 1920px: leadingMargin (14.0px) completely ignored; 73 unclipped items breached the leading margin.
       Screen width 2560px: 57 overflowing items assigned negative X coordinates (down to -2244.0) but marked isClipped=false!
       Screen width 2560px: leadingMargin (14.0px) completely ignored; 57 unclipped items breached the leading margin.
       Screen width 3840px: 25 overflowing items assigned negative X coordinates (down to -964.0) but marked isClipped=false!
       Screen width 3840px: leadingMargin (14.0px) completely ignored; 25 unclipped items breached the leading margin.
================================================================================
OVERALL VERDICT: REJECT
================================================================================
```

### 1.3 Verbatim Empirical Notch Slot Inspection Output
From `/tmp/notch_inspect`:
```
Slots near notch [1140, 1420]:
Item 21 (wid 121): x=1456.0, w=40.0, isClipped=false
Item 22 (wid 122): x=1406.0, w=40.0, isClipped=true
Item 23 (wid 123): x=1356.0, w=40.0, isClipped=true
Item 24 (wid 124): x=1306.0, w=40.0, isClipped=false   <-- Intersects notch [1140, 1420], unclipped!
Item 25 (wid 125): x=1256.0, w=40.0, isClipped=true
Item 26 (wid 126): x=1206.0, w=40.0, isClipped=true
Item 27 (wid 127): x=1156.0, w=40.0, isClipped=true
Item 28 (wid 128): x=1106.0, w=40.0, isClipped=true
Item 29 (wid 129): x=1056.0, w=40.0, isClipped=false
```

---

## 2. Logic Chain

### 2.1 Concurrency & Actor Isolation (Observation 1.2, Test 1)
- `OmniStatusItemRegistryActor` uses Swift actor isolation.
- Under 100 concurrent asynchronous tasks executing 2,000 interleaved register, read, count, and unregister operations in a `TaskGroup`, all tasks completed in 5.35ms with zero data races and zero deadlocks.
- Swift 6 strict concurrency checks passed without warnings. When item records have clean 1:1 UUID-to-WindowID mappings, actor isolation holds.

### 2.2 Mathematical Violation: Strict Weak Ordering Cycle (Observation 1.2, Test 4)
- **Code Inspection** (`StatusBarSPI.swift` lines 517–525):
  ```swift
  let sortedItems = visibleItems.sorted { lhs, rhs in
      if lhs.preferredPosition > 0 && rhs.preferredPosition > 0 {
          return lhs.preferredPosition < rhs.preferredPosition
      }
      if lhs.priority != rhs.priority {
          return lhs.priority < rhs.priority
      }
      return lhs.systemInsertOrder < rhs.systemInsertOrder
  }
  ```
- **Proof of Intransitivity Cycle**:
  Let Item A have `preferredPosition = 10, priority = 100`.  
  Let Item B have `preferredPosition = 0, priority = 200`.  
  Let Item C have `preferredPosition = 5, priority = 300`.  
  - Evaluate `A < B`: `lhs.preferredPosition > 0 && rhs.preferredPosition > 0` is false (`B.preferredPosition == 0`). Falls through to `lhs.priority < rhs.priority` (`100 < 200` is `true`). Therefore **`A < B` is true**.
  - Evaluate `B < C`: `lhs.preferredPosition > 0 && rhs.preferredPosition > 0` is false (`B.preferredPosition == 0`). Falls through to `lhs.priority < rhs.priority` (`200 < 300` is `true`). Therefore **`B < C` is true**.
  - Evaluate `C < A`: Both have `preferredPosition > 0` (`5 > 0 && 10 > 0`). Evaluates `lhs.preferredPosition < rhs.preferredPosition` (`5 < 10` is `true`). Therefore **`C < A` is true**.
- **Consequence**: `A < B`, `B < C`, and `C < A` forms a cyclic directed graph. Swift's `sort(by:)` mandates a strict weak ordering. Operating on non-transitive comparison functions produces non-deterministic item oscillation, visual jitter during layout passes, or runtime assertion crashes in debug builds.

### 2.3 Priority Inversion & System Item Misplacement (Observation 1.2, Test 4)
- The inline documentation in `StatusBarSPI.swift` line 516 states:
  `// Sort: system items (systemInsertOrder >= 0) first, then by preferred position, then priority`
- In implementation, `systemInsertOrder` is evaluated *last*, after `priority`.
- When a third-party item registers with `priority = 100, systemInsertOrder = -1`, and Apple's Control Center registers with `priority = 1000, systemInsertOrder = 0`:
  `lhs.priority != rhs.priority` evaluates `100 < 1000` as true.
  The third-party item is placed at the far right screen margin (`x = 1878.0`), displacing the system item leftward (`x = 1840.0`).
- This directly violates macOS status bar architecture where system status items (Control Center, Siri, Clock) remain pinned at the rightmost bay.

### 2.4 Notch Clearance Failure & Physical Occlusion (Observation 1.2, 1.3, Test 5)
- MacBook Pro displays feature a physical camera housing cutout in the notch region (e.g. `[1140, 1420]`).
- In `computeLayout` (`StatusBarSPI.swift` lines 535–543):
  ```swift
  var isClipped = false
  if let notch = notchBounds {
      let notchRight = notch.origin.x + notch.size.width + notchSafetyGap
      if originX < notchRight && originX + width > notch.origin.x - notchSafetyGap {
          if !item.neverClip {
              isClipped = true
          }
      }
  }
  slots.append(LayoutSlot(windowID: item.clientWindowID, frame: slotFrame, isClipped: isClipped))
  currentX -= (width + spacing)
  ```
- **Failure Mode 1**: If an item specifies `neverClip = true` (e.g. Item 24 with wid 124), `isClipped` is set to `false`. Its allocated frame is `(1306.0, 0.0, 40.0, 30.0)` — directly behind the physical notch cutout! The item is physically invisible, partially clipped by hardware plastic, and unclickable.
- **Failure Mode 2**: Even for items where `neverClip = false`, `slotFrame` coordinates are still generated inside `[1140, 1420]`.
- **Failure Mode 3**: The arbiter does not jump `currentX` over the notch. It marches directly through the notch 50px at a time. The first item to the left of the notch (Item 29) lands at `x = 1056.0` simply because previous clipped items subtracted from `currentX`, rather than jumping cleanly to the left edge `notch.origin.x - notchSafetyGap` (1128.0).

### 2.5 Screen Width Overflow & Dead Code (Observation 1.2, Test 6)
- On screens of width 1920, 2560, and 3840, when status items exceed available width, `currentX` becomes negative.
- The arbiter generates `LayoutSlot`s with `origin.x` down to `-2884.0`.
- Because clipping is *only* evaluated against `notchBounds`, overflowing items are assigned `isClipped = false`.
- The property `leadingMargin: CGFloat = 14.0` declared in line 481 is completely unreferenced in `computeLayout` (dead code). Items breach the leading margin and wrap into negative coordinates without clipping.

### 2.6 Registry State Corruption on Updates & Collisions (Observation 1.2, Test 2)
- In `OmniStatusItemRegistryActor` (`StatusBarSPI.swift` lines 447–466):
  - `windowToIDMap` is not synchronized when an existing item updates its `clientWindowID`. The old window ID remains in `windowToIDMap`, returning the new record with the wrong window ID on lookup (ghost lookups).
  - When two items share or reuse a `clientWindowID`, unregistering the first item calls `windowToIDMap.removeValue(forKey:)`, destroying the lookup for the second active item.

### 2.7 CoreGraphics Frame Normalization & Infinite Widths (Observation 1.2, Test 3)
- `let width: CGFloat = item.frame.width > 0 ? item.frame.width : 28.0`
- Under CoreGraphics, `CGRect.width` normalizes negative widths to absolute values (`CGRect(..., width: -15).width == 15.0`). Thus, negative widths bypass the fallback to 28.0 and return 15.0.
- If an item specifies `CGFloat.infinity`, `width > 0` is true, causing `currentX` and subsequent item frames to become `-inf`.

---

## 3. Challenge Report

### Challenge Summary
**Overall Risk Assessment**: **CRITICAL**

### Challenges

#### [CRITICAL] Challenge 1: Non-Transitive Sorting Predicate Violates Strict Weak Ordering
- **Assumption Challenged**: That pairwise sorting by `preferredPosition` then `priority` produces a valid order.
- **Attack Scenario**: Register items with mixed presence of `preferredPosition` and varying `priority`.
- **Blast Radius**: Causes non-deterministic sorting order, UI item jumping across frames, or crashes in `sort(by:)`.
- **Mitigation**: Partition items into distinct buckets or use a tuple key comparator:
  `(isSystem ? 0 : 1, preferredPosition > 0 ? preferredPosition : Float.greatestFiniteMagnitude, priority, systemInsertOrder)`.

#### [CRITICAL] Challenge 2: Notch Clearance Failure (Unclipped Items Occluded by Hardware)
- **Assumption Challenged**: That `neverClip` should bypass notch clipping, and that notch layout can march through cutout coordinates.
- **Attack Scenario**: Status items overflow past the right bay into the notch zone with `neverClip = true`.
- **Blast Radius**: Items are rendered directly behind the black plastic notch cutout; status bar items on the left side of the notch have erratic X coordinates depending on clipped item count.
- **Mitigation**: When `currentX - width < notchRight`, `currentX` must jump to `notch.origin.x - notchSafetyGap`. If space is exhausted, items must be clipped regardless of `neverClip`, or placed into an overflow drawer.

#### [CRITICAL] Challenge 3: Screen Width Overflow Emits Unclipped Negative Coordinates
- **Assumption Challenged**: That items will never exceed screen width or that WindowServer handles negative X.
- **Attack Scenario**: 100+ menu bar apps active on a standard 1920 or 2560 display.
- **Blast Radius**: 70+ status items emitted with negative X coordinates and `isClipped = false`. WindowServer draws windows off-screen or overlaps secondary monitors; `leadingMargin` is dead code.
- **Mitigation**: Clip any item where `originX < leadingMargin` (`isClipped = true`).

#### [HIGH] Challenge 4: System Item Priority Inversion
- **Assumption Challenged**: Code matches comment `// Sort: system items (systemInsertOrder >= 0) first`.
- **Attack Scenario**: Third-party app registers with low numerical priority (e.g. 50).
- **Blast Radius**: Third-party item displaces Control Center and Clock from the right margin.
- **Mitigation**: Check `systemInsertOrder >= 0` before checking numerical priority.

#### [HIGH] Challenge 5: Registry Ghost Lookups and Memory Leak on Window ID Update
- **Assumption Challenged**: That 1:1 bidirectional mapping between UUID and CGSWindowID is maintained across updates.
- **Attack Scenario**: Client updates status item with a new window ID, or two items share a window ID.
- **Blast Radius**: Leaked keys in `windowToIDMap`; stale lookups returning mismatched records.
- **Mitigation**: In `registerItem`, check if `items[item.id]` already exists and purge its old `clientWindowID` from `windowToIDMap`.

---

## 4. Stress Test Results Matrix

| Scenario | Expected Behavior | Actual Behavior | Result |
| :--- | :--- | :--- | :--- |
| **100 Concurrent Tasks (TaskGroup)** | Thread-safe, 0 data races, count matches | 2,000 ops executed in 5.35ms, strict concurrency verified | **PASS** |
| **Registry Update & ID Collision** | Correct bidirectional mapping, no ghost lookups | Ghost lookup on old window ID; premature map purge on collision | **FAIL** |
| **Negative Width Frame (`-15.0`)** | Fallback to default width 28.0 | `CGRect.width` normalized to `15.0`, bypassing fallback | **FAIL** |
| **Infinite Width Frame (`+inf`)** | Sanitized / clamped to max width | Slot origin and width became `-inf`, breaking downstream layout | **FAIL** |
| **Strict Weak Ordering (`sort(by:)`)** | Transitive ordering $A < B \land B < C \implies A < C$ | Cyclic violation: $A < B$, $B < C$, and $C < A$ all true | **FAIL** |
| **System Item Anchoring** | System items (`systemInsertOrder >= 0`) at far right | Third-party item with lower priority pushed system item left | **FAIL** |
| **Notch Clearance (`neverClip = true`)** | No item ever rendered in `[1140, 1420]` | Item 2024 allocated at $x=1306$, unclipped under notch | **FAIL** |
| **Notch Bay Transition** | `currentX` jumps to `notch.origin.x - safetyGap` | Blind marching: 5 items allocated inside notch cutout | **FAIL** |
| **Screen Width Overflow (1920/2560/3840)** | Items with $x < \text{leadingMargin}$ marked `isClipped` | 73 items assigned negative $X$ (down to $-2884$) with `isClipped = false` | **FAIL** |

---

## 5. Caveats

- Testing was performed on a standalone harness using the exact Swift actors and data types from `StatusBarSPI.swift`.
- Real WindowServer display hardware testing was simulated with exact coordinate math corresponding to Apple Silicon 14"/16" MacBook Pro notch geometry (`[1140, 1420]` notch bounds on 2560x1600 display modes).
- `StatusBarSPI.swift` production declarations were not modified, adhering strictly to the read-only / review-only charter.

---

## 6. Conclusion & Verdict

**Verdict: REJECT**

While `OmniStatusItemRegistryActor` demonstrates excellent raw Swift 6 actor concurrency performance under high task contention (100 concurrent tasks, 2,000 operations, zero data races), both `OmniStatusItemRegistryActor` and `OmniSlotArbiterEngineActor` exhibit critical algorithmic, mathematical, and layout flaws:
1. **Mathematical non-transitivity** in the sorting comparator violating strict weak ordering requirements.
2. **Priority inversion** allowing third-party items to displace macOS system items from the right margin.
3. **Severe notch clearance failure**, placing `neverClip` items directly inside the physical notch zone `[1140, 1420]`.
4. **Complete absence of screen width clipping and margin enforcement**, emitting hundreds of negative-coordinate layout slots.
5. **Bidirectional mapping desynchronization and memory leaks** in the registry actor.

---

## 7. Verification Method

To independently reproduce all findings and verify this rejection:

1. Inspect the test script:
   ```bash
   cat /tmp/stress_actors.swift
   ```
2. Compile under Swift 6 strict concurrency:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete \
     /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
     /tmp/stress_actors.swift -o /tmp/stress_actors
   ```
3. Execute the binary:
   ```bash
   /tmp/stress_actors
   ```
   **Expected exit code**: `1` (REJECT with detailed assertion failures).

4. Inspect notch slot placement specifically:
   ```bash
   /tmp/notch_inspect
   ```
