# Milestone M3 Review & Adversarial Critic Report: Configuration & TOML Parsing

**Reviewer**: `teamwork_preview_reviewer_m3_1`  
**Roles**: reviewer, critic  
**Target Milestone**: M3 (Configuration & TOML Parsing, Requirement R3)  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_1`  
**Date**: 2026-09-19  

---

## 1. Observation

### 1.1 Source Code Inspection

#### A. `BorderOrder` Enum (`Sources/OmniCore/OmniConfig.swift:1171-1201`)
- Defined as `public enum BorderOrder: String, Sendable, Equatable, Codable, CaseIterable`.
- Supported cases: `.belowWindow = "below"` and `.aboveWindow = "above"`.
- Static convenience aliases provided: `.below`, `.above`, and `.default = .belowWindow`.
- String initializer `init(from string: String)` tolerantly maps user strings (e.g. `"above"`, `"abovewindow"`, `"above_window"`, `"over"`, `"top"`, `"below"`, `"belowwindow"`, `"below_window"`, `"under"`, `"bottom"`) and safely defaults unknown inputs to `.belowWindow`.
- Property `windowOrderMode: WindowOrderMode` cleanly bridges `.belowWindow -> .below` and `.aboveWindow -> .above` for WindowServer atomic transactions.

#### B. `BorderConfig` Extensions (`Sources/OmniCore/OmniConfig.swift:1204-1314`)
- Added fields:
  - `public var order: BorderOrder` (default `.belowWindow`).
  - `public var followWindowRadius: Bool` (default `true`).
  - `public var fadeDuration: Double` (default `0.15`).
- Provided full suite of property aliases:
  - `borderOrder` (mapping to `order`)
  - `follow_window_radius` (mapping to `followWindowRadius`)
  - `fade_duration` (mapping to `fadeDuration`)
- Initializer supports both default values and optional overrides (`rimWidth`, `focusedColor`, `borderOrder`, `follow_window_radius`, `fade_duration`).
- `init(from decoder: Decoder)` cleanly falls back to default values (`order: .belowWindow`, `followWindowRadius: true`, `fadeDuration: 0.15`) if fields are omitted in legacy configs.

#### C. `AnimationConfig` Struct & Registries (`Sources/OmniCore/OmniConfig.swift:1533-1756`)
- Conforms to `Sendable, Equatable, Codable`.
- Fields:
  - `enabled: Bool` (default `true`).
  - `beziers: [String: CubicBezierConfig]` with default registry `defaultBeziers` (`linear`, `ease`, `easeIn`, `easeOut`, `easeInOut`, `overshoot`, `hyprland`, `myBezier`, `default`).
  - `springs: [String: SpringConfiguration]` with default registry `defaultSprings` (`snappy`, `hyprlandSnappy`, `easy`, `hyprlandEasy`, `criticallyDamped`, `missionControl`, `default`).
  - Event bindings: `windowOpen: String` (`"snappy"`), `windowClose: String` (`"snappy"`), `windowMove: String` (`"snappy"`), `workspaces: String` (`"easy"`), `overview: String` (`"missionControl"`).
  - Aliases: `window_open`, `window_close`, `window_move`, `defaultCurve`.
- Curve resolution helpers:
  - `resolveCurve(named name: String) -> AnimationCurve?`: Direct lookup in `springs`, direct lookup in `beziers`, case-insensitive dictionary fallback, and recognized static curve presets.
  - `resolveCurve(named:fallback:) -> AnimationCurve`.
  - `curve(for event: AnimationEvent) -> AnimationCurve`.
  - `curve(forEventName name: String) -> AnimationCurve`.
  - `spring(for event: AnimationEvent) -> SpringConfiguration?`.
  - `bezier(for event: AnimationEvent) -> CubicBezierConfig?`.

#### D. TOML Decoding & Defensive Clamping (`Sources/OmniCore/OmniConfig.swift:2020-2399`)
- `[borders]` parser (lines 2028–2092): Correctly extracts `order`, `border_order`, `borderOrder`, `follow_window_radius`, `followWindowRadius`, `fade_duration`, `fadeDuration`.
- `[animations]` parser (lines 2252–2390):
  - Backward compatibility: If `root["animations"]` is nil, retains default `AnimationConfig()` without throwing.
  - `beziers`: Supports 4-element arrays `[x1, y1, x2, y2]` and inline/subtables `{ x1, y1, x2, y2 }`. Guard `coords.count >= 4` prevents index out-of-bounds. Clamping of $x_1, x_2 \in [0, 1]$ is enforced by `CubicBezierConfig.init(x1:y1:x2:y2:)` (in `AnimationCurve.swift:20-23`) ensuring time monotonicity while preserving $y_1, y_2$ overshoot.
  - `springs`: Supports both physical parameter tables (`stiffness`/`k`, `damping`/`c`, `mass`) and modal parameter tables (`damping_ratio`/`zeta`, `angular_frequency`/`omega`, `mass`), as well as array syntax `[k, c, m?]`.
  - Defensive validation: Guards `k > 0, c >= 0, mass > 0` and `omega > 0, zeta >= 0, mass > 0` throw diagnostic `TOMLError.typeMismatch` instead of crashing on underlying `precondition` checks.
  - Settling thresholds: Clamped with `max(0.001, ...)`.

#### E. TOML Serialization (`Sources/OmniCore/OmniConfig.swift:1853-1960`)
- `serialize()` / `serializeToTOML()`:
  - Outputs `[borders]` including `order`, `follow_window_radius`, and `fade_duration`.
  - Outputs `[animations]` with master `enabled` toggle and discrete event curve bindings.
  - Outputs `[animations.beziers]` table with sorted key ordering.
  - Outputs `[animations.springs.<name>]` subtables with sorted keys, dumping modal, physical, and threshold parameters.
  - Properly escapes strings via `escapeTOMLString`.

### 1.2 Test Suite Inspection (`Tests/OmniCoreTests/OmniConfigTests.swift:654-965`)
15 new unit tests explicitly covering Milestone 3 functionality:
1. `testDefaultConfigIncludesAnimationsAndBorderExtensions`: Verifies defaults on `OmniConfig.default`.
2. `testAnimationCurveResolutionByName`: Tests spring, bezier, unknown (nil), and fallback resolution.
3. `testAnimationCurveResolutionForEvents`: Tests event-to-curve resolution and event rebinding.
4. `testCustomAnimationConfigParsing`: Parses custom TOML with custom spring and bezier tables.
5. `testCustomBeziersArrayAndTableSyntax`: Validates array, inline table, and subtable bezier declarations.
6. `testCustomSpringsModalAndPhysicalSyntax`: Validates modal and physical spring declarations.
7. `testBorderOrderEnumParsingAndConversion`: Tests "above" / "below", case insensitivity, and `WindowOrderMode` conversion.
8. `testBorderRadiusAndFadeDurationConfig`: Tests `follow_window_radius = false` and `fade_duration = 0.28`.
9. `testBackwardCompatibilityWithoutAnimationsSection`: Parses legacy TOML lacking `[animations]`.
10. `testRoundTripSerializationWithAnimations`: Confirms serialized TOML contains all sections and round-trips to equal config.
11. `testRoundTripCustomAnimationConfigIdempotency`: Asserts $c_1 \to s_1 \to c_2 \to s_2$ where $s_1 == s_2$ and $c_2 == c_3$.
12. `testErrorHandlingInvalidAnimationValuesFallback`: Tests non-throwing `parse` vs throwing `parseThrowing`.
13. `testMalformedBezierCoordinatesSafety`: Confirms incomplete arrays throw, and $x$-coordinates are clamped while $y$-overshoot is preserved.
14. `testSwift6ConcurrencyAndSendability`: Confirms Sendable cross-actor safety in detached Task.
15. `testSnakeCaseAndCamelCaseAnimationAliases`: Confirms bidirectional property aliases.

### 1.3 Independent Execution Results
- `swift build`: Exit code 0, 0 warnings, 0 errors (0.56s).
- `swift test --filter OmniConfigTests`: 36 tests executed, 0 failures (0.047s).
- `swift test --no-parallel`: 590 tests executed across 60 test suites, 0 failures (26.124s).
- `swift build -c release`: Exit code 0, 0 warnings, 0 errors (14.89s).
- `swift run omniblackd --check-env`: Exit code 0, Hardware Rims API AVAILABLE (`CALayer.rimColor`).
- `swift run omniblackd --probe-primitives`: Exit code 0, ALL PRIMITIVE TESTS PASSED.

---

## 2. Logic Chain

1. **Requirement R3 Alignment**:
   - `ORIGINAL_REQUEST.md` (R3) specifies:
     - Extend `OmniConfig.swift` with `AnimationConfig` (`[animations]`, `[animations.beziers]`, `[animations.springs]`).
     - Update `BorderConfig` with `order` and `follow_window_radius` (plus `fade_duration`).
   - Observations 1.1.A, 1.1.B, and 1.1.C demonstrate that all required structures, enums, fields, and registries are fully implemented with accurate default values matching the specifications.

2. **Defensive Clamping & Precondition Protection**:
   - Observation 1.1.D demonstrates that the parser guards against invalid numerical inputs (e.g. non-positive spring mass, stiffness, or angular frequency) by throwing structured `TOMLError.typeMismatch` rather than allowing fatal Swift `precondition` failures.
   - For beziers, $x$-coordinate clamping is guaranteed by `CubicBezierConfig.init` without corrupting vertical overshoot ($y$-values).

3. **Backward Compatibility Guarantee**:
   - In Observation 1.1.D and Test 9 (Observation 1.2), when legacy TOML configurations lacking `[animations]` or new `[borders]` fields are parsed, they seamlessly resolve to default animation curves and border properties without throwing errors or dropping configuration data.

4. **Serialization Idempotency & Round-Trip Fidelity**:
   - Observation 1.1.E and Tests 10 and 11 (Observation 1.2) confirm that serialized configurations retain all necessary keys and values, formatting valid TOML that parses back to an identical in-memory representation ($s_1 == s_2$, $c_2 == c_3$).

5. **Swift 6 Strict Concurrency Conformance**:
   - Observations 1.1 and 1.3 show that all data types (`BorderOrder`, `BorderConfig`, `AnimationConfig`, `AnimationEvent`, `CubicBezierConfig`, `SpringConfiguration`, `OmniConfig`) conform to `Sendable`. Both Debug and Release builds compile with zero compiler warnings under `-strict-concurrency=complete` / `.swiftLanguageMode(.v6)`.

6. **Integrity Violations Audit**:
   - Inspected source code for hardcoded test results, facade implementations, or bypasses: none exist. The TOML parsing and curve resolution algorithms execute genuine AST traversal and mathematical evaluation.
   - All tests run and pass authentically without mocking or self-certification.

---

## 3. Caveats

No caveats. The configuration and TOML parsing logic for Milestone M3 is self-contained, completely implemented, and empirically verified against both synthetic test suites and live daemon commands.

---

## 4. Conclusion

**Verdict: APPROVE**

Milestone M3 (Configuration & TOML Parsing) satisfies all requirements set forth in `ORIGINAL_REQUEST.md` (R3), `PROJECT.md`, and `AGENTS.md`:
- `BorderOrder`, `BorderConfig` extensions, and `AnimationConfig` structures are robustly implemented.
- TOML parsing is defensive, well-guarded against invalid inputs, and completely backward compatible with legacy files.
- TOML serialization is canonical and round-trip idempotent.
- Swift 6 strict concurrency checks pass with zero warnings across all build configurations.
- All 36 `OmniConfigTests` and the full 590-test project suite pass with 100% success. Zero integrity violations detected.

---

## 5. Verification Method

To independently verify this evaluation:

1. **Verify Debug and Release Builds**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected result*: Exit code 0, 0 warnings, 0 errors.

2. **Verify Milestone 3 OmniConfig Unit Tests**:
   ```bash
   swift test --filter OmniConfigTests
   ```
   *Expected result*: 36 tests pass, 0 failures.

3. **Verify Full Regression Test Suite**:
   ```bash
   swift test --no-parallel
   ```
   *Expected result*: All 590 tests across 60 suites pass.

4. **Verify Live Diagnostic Tools**:
   ```bash
   swift run omniblackd --check-env
   swift run omniblackd --probe-primitives
   ```
   *Expected result*: Diagnostics and primitives pass without errors.
