import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

// =============================================================================
// MARK: - Suite 1: Boundary & Corner Cases: Extreme Coordinates, NaN, Infinity, & Negative Damping
// =============================================================================

@Suite("OmniConfig Challenger: Boundary & Corner Cases")
struct OmniConfigBoundaryAndCornerChallengerTests {

    @Test("Extreme Bezier Coordinates: Clamping x to [0, 1] while preserving y overshoot/anticipation")
    func testExtremeBezierCoordinatesClamping() throws {
        let toml = """
        [animations.beziers]
        extreme_neg_x = [-15.0, -2.5, 0.8, 1.2]
        extreme_pos_x = [0.2, 0.4, 99.0, 1.5]
        both_extreme_x = [-50.0, -10.0, 100.0, 20.0]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)

        // 1. Check clamping
        guard let b1 = config.animations.beziers["extreme_neg_x"],
              let b2 = config.animations.beziers["extreme_pos_x"],
              let b3 = config.animations.beziers["both_extreme_x"] else {
            Issue.record("Expected custom beziers to be parsed")
            return
        }

        #expect(b1.x1 == 0.0, "x1 < 0 must be clamped to 0.0")
        #expect(b1.y1 == -2.5, "y1 must preserve negative value for anticipation")
        #expect(b1.x2 == 0.8)
        #expect(b1.y2 == 1.2)

        #expect(b2.x1 == 0.2)
        #expect(b2.x2 == 1.0, "x2 > 1 must be clamped to 1.0")
        #expect(b2.y2 == 1.5, "y2 must preserve overshoot")

        #expect(b3.x1 == 0.0, "x1 clamped to 0.0")
        #expect(b3.x2 == 1.0, "x2 clamped to 1.0")
        #expect(b3.y1 == -10.0)
        #expect(b3.y2 == 20.0)

        // 2. Oracle: Verify CubicBezierSolver runs without NaN or crashes on clamped curves
        for b in [b1, b2, b3] {
            let solver = CubicBezierSolver(config: b)
            let yStart = solver.evaluate(at: 0.0)
            let yEnd = solver.evaluate(at: 1.0)
            let yMid = solver.evaluate(at: 0.5)

            #expect(yStart == 0.0)
            #expect(yEnd == 1.0)
            #expect(!yMid.isNaN, "Solver midpoint evaluation must not be NaN")
            #expect(!yMid.isInfinite, "Solver midpoint evaluation must not be infinite")
        }
    }

    @Test("Infinity and NaN Bezier Handling: Lexer and Parser Stability")
    func testInfinityAndNaNBezierHandling() {
        // Infinity coordinates in TOML
        let infToml = """
        [animations.beziers]
        inf_curve = [-inf, -1.0, inf, 2.0]
        """
        if let config = try? OmniConfig.parseThrowing(toml: infToml),
           let b = config.animations.beziers["inf_curve"] {
            #expect(b.x1 == 0.0, "-inf clamped to 0.0")
            #expect(b.x2 == 1.0, "+inf clamped to 1.0")
        }

        // NaN coordinates in TOML: should parse without crashing the parser
        let nanToml = """
        [animations.beziers]
        nan_curve = [nan, 0.2, 0.8, 1.0]
        """
        // Either parses with nan or handles gracefully without fatal error
        let parsed = OmniConfig.parse(toml: nanToml)
        #expect(parsed.borders.enabled == OmniConfig.default.borders.enabled)
    }

    @Test("Negative Damping Rejection Oracle across Physical, Modal, and Array Springs")
    func testNegativeDampingRejection() {
        // 1. Negative physical damping in table
        let tomlPhysicalNegDamp = """
        [animations.springs.neg_damp]
        stiffness = 500.0
        damping = -10.0
        mass = 1.0
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlPhysicalNegDamp)
        }

        // 2. Negative modal damping ratio
        let tomlModalNegZeta = """
        [animations.springs.neg_zeta]
        damping_ratio = -0.5
        angular_frequency = 30.0
        mass = 1.0
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlModalNegZeta)
        }

        // 3. Negative damping in array format [stiffness, damping, mass]
        let tomlArrayNegDamp = """
        [animations.springs]
        arr_neg = [800.0, -15.0, 1.0]
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlArrayNegDamp)
        }

        // 4. Non-positive stiffness (k <= 0)
        let tomlZeroStiff = """
        [animations.springs.zero_stiff]
        stiffness = 0.0
        damping = 20.0
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlZeroStiff)
        }

        // 5. Non-positive mass (m <= 0)
        let tomlZeroMass = """
        [animations.springs.zero_mass]
        stiffness = 500.0
        damping = 20.0
        mass = 0.0
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlZeroMass)
        }

        // 6. Non-positive angular frequency (omega <= 0)
        let tomlZeroOmega = """
        [animations.springs.zero_omega]
        damping_ratio = 0.8
        angular_frequency = 0.0
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlZeroOmega)
        }

        // 7. Non-throwing parse fallback safely recovers to .default
        let safeConfig = OmniConfig.parse(toml: tomlPhysicalNegDamp)
        #expect(safeConfig == OmniConfig.default)
    }

    @Test("Missing Tables and Empty Input Robustness")
    func testMissingTablesAndEmptyInput() throws {
        // Completely empty string
        let emptyConfig = try OmniConfig.parseThrowing(toml: "")
        #expect(emptyConfig == OmniConfig.default)

        // Whitespace and comments only
        let commentConfig = try OmniConfig.parseThrowing(toml: "   \n# Just a comment\n\n\t   \n")
        #expect(commentConfig == OmniConfig.default)

        // Only [borders] specified
        let onlyBorders = try OmniConfig.parseThrowing(toml: "[borders]\nwidth = 5.0\n")
        #expect(onlyBorders.borders.width == 5.0)
        #expect(onlyBorders.borders.order == .belowWindow)
        #expect(onlyBorders.dwindle == OmniConfig.default.dwindle)
        #expect(onlyBorders.rules == OmniConfig.default.rules)
        #expect(onlyBorders.hotkeys == OmniConfig.default.hotkeys)
        #expect(onlyBorders.animations == OmniConfig.default.animations)

        // Only [animations] specified with no sub-tables
        let onlyAnim = try OmniConfig.parseThrowing(toml: "[animations]\nenabled = false\n")
        #expect(!onlyAnim.animations.enabled)
        #expect(onlyAnim.animations.beziers == AnimationConfig.defaultBeziers)
        #expect(onlyAnim.animations.springs == AnimationConfig.defaultSprings)
        #expect(onlyAnim.borders == OmniConfig.default.borders)
    }

    @Test("Empty Strings and Fallbacks in Key Values")
    func testEmptyStringsAndFallbacks() throws {
        let toml = """
        [borders]
        order = ""
        color = ""
        unfocused_color = ""

        [animations]
        window_open = ""
        window_close = ""
        window_move = "   "
        """

        let config = try OmniConfig.parseThrowing(toml: toml)

        // BorderOrder empty string fallback
        #expect(config.borders.order == .belowWindow)
        #expect(config.borders.color == "")
        #expect(config.borders.unfocusedColor == "")

        // Animation curve resolution with empty or whitespace names falls back to default curves
        #expect(config.animations.resolveCurve(named: "") == nil)
        #expect(config.animations.resolveCurve(named: "   ") == nil)
        #expect(config.animations.curve(for: .windowOpen) == .hyprlandSnappy)
        #expect(config.animations.curve(for: .windowClose) == .hyprlandSnappy)
        #expect(config.animations.curve(for: .windowMove) == .hyprlandSnappy)
    }
}

// =============================================================================
// MARK: - Suite 2: Backward Compatibility Oracle
// =============================================================================

@Suite("OmniConfig Challenger: Backward Compatibility Oracle")
struct OmniConfigBackwardCompatibilityChallengerTests {

    @Test("Legacy TOML without [animations] table populates all M3 animation defaults cleanly")
    func testLegacyTOMLWithoutAnimationsTable() throws {
        let legacyToml = """
        # Legacy OmniBlack Config (pre-M3)
        [borders]
        enabled = true
        width = 3.0
        color = "#AABBCC"
        radius = 12.0
        followSystemAXBorders = false

        [dwindle]
        defaultSplitRatio = 1.1
        innerGap = 8.0
        outerGap = 10.0
        singleWindowMode = "monocle"

        [rules]
        float = ["com.apple.calculator"]
        ignore = ["Dock"]

        [[hotkeys]]
        binding = "Option+h"
        action = "focus_left"
        """

        let config = try OmniConfig.parseThrowing(toml: legacyToml)

        // 1. Verify legacy fields preserved
        #expect(config.borders.width == 3.0)
        #expect(config.borders.color == "#AABBCC")
        #expect(config.borders.radius == 12.0)
        #expect(config.dwindle.defaultSplitRatio == 1.1)
        #expect(config.dwindle.innerGap == 8.0)
        #expect(config.rules.float == ["com.apple.calculator"])
        #expect(config.hotkeys.count == 1)

        // 2. Verify M3 border extensions populated cleanly
        #expect(config.borders.order == .belowWindow)
        #expect(config.borders.borderOrder == .belowWindow)
        #expect(config.borders.followWindowRadius == true)
        #expect(config.borders.follow_window_radius == true)
        #expect(config.borders.fadeDuration == 0.15)
        #expect(config.borders.fade_duration == 0.15)

        // 3. Verify M3 animation config populated cleanly with defaults
        #expect(config.animations.enabled == true)
        #expect(config.animations.windowOpen == "snappy")
        #expect(config.animations.windowClose == "snappy")
        #expect(config.animations.windowMove == "snappy")
        #expect(config.animations.workspaces == "easy")
        #expect(config.animations.overview == "missionControl")

        // 4. Verify all default beziers and springs are registered and resolvable
        #expect(config.animations.beziers.count >= 8)
        #expect(config.animations.springs.count >= 6)
        #expect(config.animations.resolveCurve(named: "snappy") == .hyprlandSnappy)
        #expect(config.animations.resolveCurve(named: "easy") == .hyprlandEasy)
        #expect(config.animations.resolveCurve(named: "overshoot") == .overshoot)
        #expect(config.animations.resolveCurve(named: "hyprland") == .hyprlandBezier)

        // 5. Verify event curves resolve cleanly
        #expect(config.animations.curve(for: .windowOpen) == .hyprlandSnappy)
        #expect(config.animations.curve(for: .windowMove) == .hyprlandSnappy)
        #expect(config.animations.curve(for: .workspaces) == .hyprlandEasy)
        #expect(config.animations.curve(for: .overview) == .missionControl)
    }

    @Test("Legacy Border Table without M3 Order/Radius/Fade populates default fields")
    func testLegacyBorderTableOmission() throws {
        let toml = """
        [borders]
        width = 4.0
        color = "#123456"
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        #expect(config.borders.width == 4.0)
        #expect(config.borders.color == "#123456")
        #expect(config.borders.order == .belowWindow)
        #expect(config.borders.followWindowRadius == true)
        #expect(config.borders.fadeDuration == 0.15)
    }
}

// =============================================================================
// MARK: - Suite 3: Roundtrip Idempotency Oracle
// =============================================================================

@Suite("OmniConfig Challenger: Roundtrip Idempotency Oracle")
struct OmniConfigRoundtripIdempotencyChallengerTests {

    @Test("Default Config Roundtrip Idempotency (C0 -> S0 -> C1 -> S1 -> C2)")
    func testDefaultConfigRoundtripIdempotency() throws {
        let c0 = OmniConfig.default
        let s0 = c0.serialize()

        let c1 = try OmniConfig.parseThrowing(toml: s0)
        #expect(c0 == c1, "First deserialization must strictly equal default config")

        let s1 = c1.serialize()
        #expect(s0 == s1, "Serialization of deserialized default config must be identical")

        let c2 = try OmniConfig.parseThrowing(toml: s1)
        #expect(c1 == c2, "Second deserialization must strictly equal first deserialization")
    }

    @Test("Rich Custom Config Roundtrip Idempotency across All Milestone M3 Fields")
    func testRichCustomConfigRoundtripIdempotency() throws {
        var custom = OmniConfig()

        // Custom borders with M3 fields
        custom.borders.enabled = false
        custom.borders.width = 3.75
        custom.borders.color = "#E0245E"
        custom.borders.unfocusedColor = "#17BF63"
        custom.borders.radius = 14.5
        custom.borders.followSystemAXBorders = true
        custom.borders.order = .aboveWindow
        custom.borders.followWindowRadius = false
        custom.borders.fadeDuration = 0.32

        // Custom animations with M3 fields
        custom.animations.enabled = true
        custom.animations.windowOpen = "fastSpring"
        custom.animations.windowClose = "snappy"
        custom.animations.windowMove = "customBezier"
        custom.animations.workspaces = "criticallyDamped"
        custom.animations.overview = "heavyModal"

        // Custom Beziers (including negative anticipation y and overshoot y)
        custom.animations.beziers["customBezier"] = CubicBezierConfig(x1: 0.15, y1: -0.4, x2: 0.35, y2: 1.25)
        custom.animations.beziers["gentleEase"] = CubicBezierConfig(x1: 0.4, y1: 0.0, x2: 0.6, y2: 1.0)

        // Custom Springs (physical format)
        custom.animations.springs["fastSpring"] = SpringConfiguration(
            stiffness: 1500.0,
            damping: 80.0,
            mass: 1.5,
            velocityThreshold: 0.05,
            displacementThreshold: 0.01
        )

        // Custom Springs (modal format)
        custom.animations.springs["heavyModal"] = SpringConfiguration(
            dampingRatio: 0.95,
            angularFrequency: 25.0,
            mass: 2.0,
            velocityThreshold: 0.02,
            displacementThreshold: 0.005
        )

        // Custom Dwindle, Rules, Hotkeys
        custom.dwindle.defaultSplitRatio = 1.25
        custom.dwindle.innerGap = 16.0
        custom.rules.float = ["com.apple.Preview", "com.apple.QuickTimePlayerX"]
        custom.hotkeys = [
            HotkeyBinding(binding: "Option+Return", action: "spawn_terminal"),
            HotkeyBinding(binding: "Option+Shift+q", action: "close_window")
        ]

        // 3-step cycle: C1 -> S1 -> C2 -> S2 -> C3
        let s1 = custom.serialize()
        let c2 = try OmniConfig.parseThrowing(toml: s1)

        #expect(custom.borders == c2.borders, "Borders must match after roundtrip")
        #expect(custom.animations.enabled == c2.animations.enabled)
        #expect(custom.animations.windowOpen == c2.animations.windowOpen)
        #expect(custom.animations.windowMove == c2.animations.windowMove)
        #expect(custom.animations.beziers == c2.animations.beziers)
        #expect(custom.animations.springs == c2.animations.springs)
        #expect(custom == c2, "C1 must equal C2")

        let s2 = c2.serialize()
        #expect(s1 == s2, "Serialization s1 must equal s2 (strict string idempotency)")

        let c3 = try OmniConfig.parseThrowing(toml: s2)
        #expect(c2 == c3, "C2 must equal C3")
    }

    @Test("Special Character Escaping and Roundtrip Preservation")
    func testSpecialCharacterEscapingRoundtrip() throws {
        var cfg = OmniConfig()
        cfg.dwindle.singleWindowMode = "quote\"and\\slash\nnewline"
        cfg.rules.float = ["App with \"quotes\" and \\backslashes\\"]
        cfg.hotkeys = [
            HotkeyBinding(binding: "Option+Space", action: "exec", args: ["echo \"hello world\"", "arg\\with\\slash"])
        ]

        let serialized = cfg.serialize()
        let parsed = try OmniConfig.parseThrowing(toml: serialized)

        #expect(parsed.dwindle.singleWindowMode == cfg.dwindle.singleWindowMode)
        #expect(parsed.rules.float == cfg.rules.float)
        #expect(parsed.hotkeys.first?.args == cfg.hotkeys.first?.args)
    }
}

// =============================================================================
// MARK: - Suite 4: Border Order Parsing & Fallback Oracle
// =============================================================================

@Suite("OmniConfig Challenger: Border Order Parsing & Fallback Oracle")
struct OmniConfigBorderOrderChallengerTests {

    @Test("BorderOrder from string: Case-insensitivity, aliases, and whitespace tolerance")
    func testBorderOrderStringParsingMatrix() {
        let aboveCases = [
            "above", "ABOVE", "Above", "aBoVe",
            "abovewindow", "AboveWindow", "ABOVEWINDOW",
            "above_window", "Above_Window", "ABOVE_WINDOW",
            "over", "OVER", "Over",
            "top", "TOP", "Top",
            "  above  ", "\tabove_window\n"
        ]

        for token in aboveCases {
            #expect(BorderOrder(from: token) == .aboveWindow, "Token '\(token)' must parse to .aboveWindow")
        }

        let belowCases = [
            "below", "BELOW", "Below", "bElOw",
            "belowwindow", "BelowWindow", "BELOWWINDOW",
            "below_window", "Below_Window", "BELOW_WINDOW",
            "under", "UNDER", "Under",
            "bottom", "BOTTOM", "Bottom",
            "  below  ", "\tbelow_window\n"
        ]

        for token in belowCases {
            #expect(BorderOrder(from: token) == .belowWindow, "Token '\(token)' must parse to .belowWindow")
        }
    }

    @Test("BorderOrder fallback: Unknown or malformed string tokens safely default to .belowWindow")
    func testBorderOrderInvalidFallback() {
        let invalidTokens = [
            "invalid", "unknown", "middle", "center", "none",
            "", "   ", "12345", "!@#$%", "behind", "front"
        ]

        for token in invalidTokens {
            #expect(BorderOrder(from: token) == .belowWindow, "Invalid token '\(token)' must fall back to .belowWindow")
        }
    }

    @Test("BorderOrder TOML parsing and WindowOrderMode mapping")
    func testBorderOrderTOMLParsingAndWindowOrderMode() throws {
        // Above
        let tomlAbove = """
        [borders]
        order = "Above_Window"
        """
        let cfgAbove = try OmniConfig.parseThrowing(toml: tomlAbove)
        #expect(cfgAbove.borders.order == .aboveWindow)
        #expect(cfgAbove.borders.order.windowOrderMode == .above)

        // Below
        let tomlBelow = """
        [borders]
        order = "UNDER"
        """
        let cfgBelow = try OmniConfig.parseThrowing(toml: tomlBelow)
        #expect(cfgBelow.borders.order == .belowWindow)
        #expect(cfgBelow.borders.order.windowOrderMode == .below)

        // Invalid string falls back to .belowWindow
        let tomlInvalid = """
        [borders]
        order = "unrecognized_order_mode"
        """
        let cfgInvalid = try OmniConfig.parseThrowing(toml: tomlInvalid)
        #expect(cfgInvalid.borders.order == .belowWindow)
        #expect(cfgInvalid.borders.order.windowOrderMode == .below)

        // Non-string type throws error in parseThrowing
        let tomlNumber = """
        [borders]
        order = 12345
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: tomlNumber)
        }
    }
}

// =============================================================================
// MARK: - Suite 5: High-Concurrency & Stress Fuzzing Harness
// =============================================================================

@Suite("OmniConfig Challenger: High-Concurrency & Stress Fuzzing Harness")
struct OmniConfigConcurrencyAndFuzzingChallengerTests {

    @Test("High-Concurrency Stress Harness: 20 parallel tasks decoding and serializing configs")
    func testConcurrentParsingAndSerializationStress() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<20 {
                group.addTask {
                    var cfg = OmniConfig.default
                    cfg.animations.enabled = (i % 2 == 0)
                    cfg.borders.order = (i % 3 == 0) ? .aboveWindow : .belowWindow
                    cfg.borders.fadeDuration = 0.10 + Double(i) * 0.01
                    cfg.dwindle.innerGap = CGFloat(10 + i)

                    let toml = cfg.serialize()
                    let parsed = try OmniConfig.parseThrowing(toml: toml)
                    let serialized = parsed.serialize()
                    let roundtripped = try OmniConfig.parseThrowing(toml: serialized)
                    #expect(parsed == roundtripped)
                    #expect(parsed.borders.order == cfg.borders.order)
                    #expect(parsed.animations.enabled == cfg.animations.enabled)
                }
            }
            try await group.waitForAll()
        }
    }

    @Test("Malformed TOML Fuzzing Oracle: 20 corrupted inputs throw TOMLError or cleanly fall back")
    func testMalformedTOMLFuzzingHarness() {
        let corruptedInputs = [
            "[borders",
            "borders] width = 4",
            "[borders]\nwidth = ",
            "[borders]\nwidth = [1, 2, 3]",
            "[borders]\ncolor = 12345",
            "[borders]\nenabled = \"true\"",
            "[[hotkeys]]\nbinding = ",
            "[[hotkeys\naction = \"test\"",
            "[animations]\nenabled = 1",
            "[animations.beziers]\ncurve = [1, 2]",
            "[animations.beziers]\ncurve = [1, 2, 3]",
            "[animations.beziers]\ncurve = \"not_an_array\"",
            "[animations.springs.s]\nstiffness = \"fast\"",
            "[animations.springs.s]\nstiffness = 100",
            "[animations.springs.s]\nno_valid_fields = true",
            "key = \"unterminated string literal",
            "key = 'invalid quote",
            "=== invalid syntax ===",
            "[a.b.c.d.e.f.g]",
            "key = \u{00}"
        ]

        for (index, badTOML) in corruptedInputs.enumerated() {
            // 1. parseThrowing must either throw a TOMLError or successfully parse without crashing
            do {
                _ = try OmniConfig.parseThrowing(toml: badTOML)
            } catch {
                // Expected to throw TOMLError
                #expect(error is TOMLError, "Input #\(index) should throw TOMLError, got \(type(of: error)): \(error)")
            }

            // 2. Non-throwing parse must safely return a non-nil valid config without crashing
            let fallback = OmniConfig.parse(toml: badTOML)
            #expect(fallback.borders.width >= 0.0, "Fallback config must be well-formed")
        }
    }

    @Test("Physical Spring Dynamics Consistency Oracle: Modal vs Physical formula equivalence")
    func testPhysicalSpringDynamicsConsistency() throws {
        // When modal parameters are given:
        // k = m * omega^2
        // c = 2 * zeta * sqrt(k * m) = 2 * zeta * m * omega
        let toml = """
        [animations.springs.test_harmonic]
        damping_ratio = 0.85
        angular_frequency = 40.0
        mass = 2.0
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        guard let spring = config.animations.springs["test_harmonic"] else {
            Issue.record("Expected spring to be parsed")
            return
        }

        let expectedK = 2.0 * (40.0 * 40.0) // 3200.0
        let expectedC = 2.0 * 0.85 * 2.0 * 40.0 // 136.0

        #expect(abs(spring.stiffness - expectedK) < 1e-6, "Stiffness should match harmonic formula")
        #expect(abs(spring.damping - expectedC) < 1e-6, "Damping should match harmonic formula")
        #expect(abs(spring.dampingRatio - 0.85) < 1e-6)
        #expect(abs(spring.angularFrequency - 40.0) < 1e-6)
    }
}
