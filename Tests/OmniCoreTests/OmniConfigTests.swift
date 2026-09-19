import XCTest
import CoreGraphics
@testable import OmniCore
import OmniUI

final class OmniConfigTests: XCTestCase {

    // MARK: - Baseline Existing Tests (Preserved 100%)

    func testDefaultConfigSerializationAndParsing() {
        let defaultConfig = OmniConfig.default
        let serialized = defaultConfig.serialize()

        XCTAssertTrue(serialized.contains("[borders]"))
        XCTAssertTrue(serialized.contains("[dwindle]"))
        XCTAssertTrue(serialized.contains("[rules]"))
        XCTAssertTrue(serialized.contains("[[hotkeys]]"))

        let parsed = OmniConfig.parse(toml: serialized)
        XCTAssertEqual(parsed.borders.enabled, defaultConfig.borders.enabled)
        XCTAssertEqual(parsed.borders.width, defaultConfig.borders.width)
        XCTAssertEqual(parsed.borders.color, defaultConfig.borders.color)
        XCTAssertEqual(parsed.borders.radius, defaultConfig.borders.radius)

        XCTAssertEqual(parsed.dwindle.defaultSplitRatio, defaultConfig.dwindle.defaultSplitRatio)
        XCTAssertEqual(parsed.dwindle.innerGap, defaultConfig.dwindle.innerGap)
        XCTAssertEqual(parsed.dwindle.outerGap, defaultConfig.dwindle.outerGap)

        XCTAssertEqual(parsed.rules.float.count, defaultConfig.rules.float.count)
        XCTAssertEqual(parsed.rules.ignore.count, defaultConfig.rules.ignore.count)
        XCTAssertEqual(parsed.hotkeys.count, defaultConfig.hotkeys.count)
    }

    func testCustomConfigParsing() {
        let customToml = """
        [borders]
        enabled = false
        width = 4.5
        color = "#FF00AA"
        radius = 16.0
        followSystemAXBorders = true

        [dwindle]
        defaultSplitRatio = 1.2
        splitWidthMultiplier = 1.5
        smartSplit = false
        innerGap = 12.0
        outerGap = 16.0
        singleWindowMode = "fit"

        [rules]
        float = ["com.apple.Calculator", "com.apple.Notes"]
        ignore = ["SpecialDaemon"]

        [[hotkeys]]
        binding = "Option+h"
        action = "focus_left"

        [[hotkeys]]
        binding = "Control+Option+Shift+Command+1"
        action = "custom_super_action"
        """

        let config = OmniConfig.parse(toml: customToml)

        XCTAssertFalse(config.borders.enabled)
        XCTAssertEqual(config.borders.width, 4.5)
        XCTAssertEqual(config.borders.color, "#FF00AA")
        XCTAssertEqual(config.borders.radius, 16.0)
        XCTAssertTrue(config.borders.followSystemAXBorders)

        XCTAssertEqual(config.dwindle.defaultSplitRatio, 1.2)
        XCTAssertEqual(config.dwindle.splitWidthMultiplier, 1.5)
        XCTAssertFalse(config.dwindle.smartSplit)
        XCTAssertEqual(config.dwindle.innerGap, 12.0)
        XCTAssertEqual(config.dwindle.outerGap, 16.0)
        XCTAssertEqual(config.dwindle.singleWindowMode, "fit")

        XCTAssertEqual(config.rules.float, ["com.apple.Calculator", "com.apple.Notes"])
        XCTAssertEqual(config.rules.ignore, ["SpecialDaemon"])

        XCTAssertEqual(config.hotkeys.count, 2)
        XCTAssertEqual(config.hotkeys[0].binding, "Option+h")
        XCTAssertEqual(config.hotkeys[0].action, "focus_left")
        XCTAssertEqual(config.hotkeys[1].binding, "Control+Option+Shift+Command+1")
        XCTAssertEqual(config.hotkeys[1].action, "custom_super_action")

        let settings = config.dwindle.toDwindleSettings()
        XCTAssertEqual(settings.defaultSplitRatio, 1.2)
        XCTAssertEqual(settings.singleWindowMode, .fit)
    }

    func testHotkeyParserKeyChords() {
        // Option + Left Arrow (123)
        let chord1 = SkyLightHotkeyEngine.parse(binding: "Option+Left Arrow")
        XCTAssertNotNil(chord1)
        XCTAssertEqual(chord1?.keyCode, 123)
        XCTAssertTrue(chord1?.modifiers.contains(.maskAlternate) ?? false)
        XCTAssertFalse(chord1?.modifiers.contains(.maskShift) ?? true)

        // Option + Shift + Right Arrow (124)
        let chord2 = SkyLightHotkeyEngine.parse(binding: "Option+Shift+Right Arrow")
        XCTAssertNotNil(chord2)
        XCTAssertEqual(chord2?.keyCode, 124)
        XCTAssertTrue(chord2?.modifiers.contains(.maskAlternate) ?? false)
        XCTAssertTrue(chord2?.modifiers.contains(.maskShift) ?? false)

        // Control + Option + Up Arrow (126)
        let chord3 = SkyLightHotkeyEngine.parse(binding: "Control+Option+Up")
        XCTAssertNotNil(chord3)
        XCTAssertEqual(chord3?.keyCode, 126)
        XCTAssertTrue(chord3?.modifiers.contains(.maskControl) ?? false)
        XCTAssertTrue(chord3?.modifiers.contains(.maskAlternate) ?? false)

        // Command + Space (49)
        let chord4 = SkyLightHotkeyEngine.parse(binding: "Command+Space")
        XCTAssertNotNil(chord4)
        XCTAssertEqual(chord4?.keyCode, 49)
        XCTAssertTrue(chord4?.modifiers.contains(.maskCommand) ?? false)

        // Option + g (5)
        let chord5 = SkyLightHotkeyEngine.parse(binding: "Option+g")
        XCTAssertNotNil(chord5)
        XCTAssertEqual(chord5?.keyCode, 5)

        // Function Key F11 (103)
        let chord6 = SkyLightHotkeyEngine.parse(binding: "F11")
        XCTAssertNotNil(chord6)
        XCTAssertEqual(chord6?.keyCode, 103)

        // Invalid binding string
        let invalid = SkyLightHotkeyEngine.parse(binding: "NonExistentKey123")
        XCTAssertNil(invalid)
    }

    func testSkyLightHotkeyEngineDispatch() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Win1")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Win2")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)

        let hotkeyEngine = SkyLightHotkeyEngine(windowManager: wm)

        final class TestFlag: @unchecked Sendable {
            var value = false
        }
        let customCalled = TestFlag()

        hotkeyEngine.registerCustomHandler(for: "custom_ping") {
            customCalled.value = true
        }
        let customChord = KeyChord(keyCode: 50, modifiers: [.maskCommand]) // Cmd+`
        hotkeyEngine.register(chord: customChord, action: .toggleOverview)
        hotkeyEngine.registerCustomHandler(for: "toggle_overview") {
            customCalled.value = true
        }

        // Test event interception for handled hotkey
        let handled = hotkeyEngine.handleKeyEvent(keyCode: 50, flags: [.maskCommand])
        XCTAssertTrue(handled)
        XCTAssertTrue(customCalled.value)

        // Test unhandled event returns false (passes through)
        let unhandled = hotkeyEngine.handleKeyEvent(keyCode: 99, flags: [])
        XCTAssertFalse(unhandled)
    }

    // MARK: - Milestone M3 (R3) Expanded Unit Tests

    /// TOML-01: Comprehensive parsing of valid full configuration.
    func testValidFullConfigParsing() throws {
        let toml = """
        [borders]
        enabled = true
        width = 3.0
        color = "#33D17A"
        unfocused_color = "#1E1E1E80"
        radius = 12.0
        followSystemAXBorders = true

        [dwindle]
        defaultSplitRatio = 1.1
        splitWidthMultiplier = 1.4
        smartSplit = true
        innerGap = 10.0
        outerGap = 14.0
        singleWindowMode = "tiled"

        [rules]
        float = ["com.apple.finder", "com.apple.calculator"]
        ignore = ["Dock", "Window Server"]

        [[rules]]
        bundle_id = "com.apple.Safari"
        title_regex = "^Picture in Picture$"
        floating = true
        workspace = 2
        ignore = false

        [[hotkeys]]
        binding = "Option+h"
        action = "focus_left"

        [[hotkeys]]
        binding = "Option+Shift+Return"
        action = "spawn_terminal"
        args = ["alacritty", "--fullscreen"]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertTrue(config.borders.enabled)
        XCTAssertEqual(config.borders.width, 3.0)
        XCTAssertEqual(config.borders.color, "#33D17A")
        XCTAssertEqual(config.borders.unfocusedColor, "#1E1E1E80")
        XCTAssertEqual(config.borders.radius, 12.0)
        XCTAssertTrue(config.borders.followSystemAXBorders)

        XCTAssertEqual(config.dwindle.defaultSplitRatio, 1.1)
        XCTAssertEqual(config.dwindle.splitWidthMultiplier, 1.4)
        XCTAssertTrue(config.dwindle.smartSplit)
        XCTAssertEqual(config.dwindle.innerGap, 10.0)
        XCTAssertEqual(config.dwindle.outerGap, 14.0)
        XCTAssertEqual(config.dwindle.singleWindowMode, "tiled")

        XCTAssertEqual(config.rules.float, ["com.apple.finder", "com.apple.calculator"])
        XCTAssertEqual(config.rules.ignore, ["Dock", "Window Server"])

        XCTAssertEqual(config.rules.rules.count, 1)
        XCTAssertEqual(config.rules.rules[0].bundleID, "com.apple.Safari")
        XCTAssertEqual(config.rules.rules[0].titleRegex, "^Picture in Picture$")
        XCTAssertEqual(config.rules.rules[0].floating, true)
        XCTAssertEqual(config.rules.rules[0].workspace, 2)
        XCTAssertEqual(config.rules.rules[0].ignore, false)

        XCTAssertEqual(config.hotkeys.count, 2)
        XCTAssertEqual(config.hotkeys[0].binding, "Option+h")
        XCTAssertEqual(config.hotkeys[0].action, "focus_left")
        XCTAssertEqual(config.hotkeys[1].binding, "Option+Shift+Return")
        XCTAssertEqual(config.hotkeys[1].action, "spawn_terminal")
        XCTAssertEqual(config.hotkeys[1].args, ["alacritty", "--fullscreen"])
    }

    /// TOML-02: Dwindle settings conversion across all modes.
    func testDwindleSettingsConversion() {
        var cfg = DwindleConfig(
            defaultSplitRatio: 1.25,
            splitWidthMultiplier: 1.5,
            smartSplit: false,
            innerGap: 6.0,
            outerGap: 10.0,
            singleWindowMode: "fullscreen"
        )
        var settings = cfg.toDwindleSettings()
        XCTAssertEqual(settings.defaultSplitRatio, 1.25)
        XCTAssertEqual(settings.splitWidthMultiplier, 1.5)
        XCTAssertFalse(settings.smartSplit)
        XCTAssertEqual(settings.innerGap, 6.0)
        XCTAssertEqual(settings.outerGaps.top, 10.0)
        XCTAssertEqual(settings.singleWindowMode, .fullscreen)

        cfg.singleWindowMode = "tiled"
        settings = cfg.toDwindleSettings()
        XCTAssertEqual(settings.singleWindowMode, .tiled)

        cfg.singleWindowMode = "fit"
        settings = cfg.toDwindleSettings()
        XCTAssertEqual(settings.singleWindowMode, .fit)

        cfg.singleWindowMode = "unknown"
        settings = cfg.toDwindleSettings()
        XCTAssertEqual(settings.singleWindowMode, .fullscreen)
    }

    /// TOML-03: Comments handling (full line, indented, inline, on arrays).
    func testCommentsHandling() throws {
        let toml = """
        # Root configuration header comment
            # Indented header comment

        [borders]
        # Section level comment
        width = 4.0 # Inline comment after float
        color = "#123456" # Inline comment after hex color
        enabled = false # Inline comment after boolean

        [rules]
        float = [
            # Array start comment
            "com.apple.Notes", # Inline array comment
            "com.apple.Calculator",
            # Array trailing comment
        ]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.width, 4.0)
        XCTAssertEqual(config.borders.color, "#123456")
        XCTAssertFalse(config.borders.enabled)
        XCTAssertEqual(config.rules.float, ["com.apple.Notes", "com.apple.Calculator"])
    }

    /// TOML-04: Hash preservation inside string literals.
    func testStringLiteralHashPreservation() throws {
        let toml = """
        [borders]
        color = "#33D17A"
        unfocused_color = "#FF00AA80"

        [rules]
        float = ["App #1", "Channel #general"]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.color, "#33D17A")
        XCTAssertEqual(config.borders.unfocusedColor, "#FF00AA80")
        XCTAssertEqual(config.rules.float, ["App #1", "Channel #general"])
    }

    /// TOML-05: Numeric format interchangeability (integers, floats, decimals).
    func testNumericFormatInterchangeability() throws {
        let toml = """
        [borders]
        width = 3
        radius = 12

        [dwindle]
        defaultSplitRatio = 0.8
        splitWidthMultiplier = 2
        innerGap = 5
        outerGap = 10.5
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.width, 3.0)
        XCTAssertEqual(config.borders.radius, 12.0)
        XCTAssertEqual(config.dwindle.defaultSplitRatio, 0.8)
        XCTAssertEqual(config.dwindle.splitWidthMultiplier, 2.0)
        XCTAssertEqual(config.dwindle.innerGap, 5.0)
        XCTAssertEqual(config.dwindle.outerGap, 10.5)
    }

    /// TOML-06: String escape sequences.
    func testStringEscapeSequences() throws {
        let toml = """
        [rules]
        float = [
            "escaped \\"quote\\"",
            "line1\\nline2",
            "tab\\tseparated",
            "back\\\\slash",
            "unicode \\u0041\\u0042"
        ]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.rules.float[0], "escaped \"quote\"")
        XCTAssertEqual(config.rules.float[1], "line1\nline2")
        XCTAssertEqual(config.rules.float[2], "tab\tseparated")
        XCTAssertEqual(config.rules.float[3], "back\\slash")
        XCTAssertEqual(config.rules.float[4], "unicode AB")
    }

    /// TOML-07: Hex color parsing formats with CGColor.
    func testHexColorParsingFormats() {
        let color6 = CGColor.parseHex("#33D17A")
        XCTAssertNotNil(color6)
        XCTAssertEqual(color6?.components?.count, 4)

        let color8 = CGColor.parseHex("#33D17A80")
        XCTAssertNotNil(color8)
        let alpha = color8?.alpha ?? 0
        XCTAssertTrue(abs(alpha - (128.0 / 255.0)) < 0.01)

        let bareHex = CGColor.parseHex("33D17A")
        XCTAssertNotNil(bareHex)

        let lowercase = CGColor.parseHex("#ff00aa")
        XCTAssertNotNil(lowercase)

        let invalidChar = CGColor.parseHex("#GGGGGG")
        XCTAssertNil(invalidChar)

        let invalidLen = CGColor.parseHex("#12345")
        XCTAssertNil(invalidLen)
    }

    /// TOML-08: Multiline arrays with trailing commas.
    func testMultilineArraysWithTrailingCommas() throws {
        let toml = """
        [rules]
        float = [
            "item1",
            "item2",
            "item3",
        ]
        ignore = [
            "proc1",
            "proc2",
        ]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.rules.float, ["item1", "item2", "item3"])
        XCTAssertEqual(config.rules.ignore, ["proc1", "proc2"])
    }

    /// TOML-09: Empty arrays and whitespace tolerance.
    func testEmptyArraysAndWhitespaceTolerance() throws {
        let toml = """


        [borders]
           width   =   4.0   
           color =   "#FFFFFF"   

        [rules]
        float = [  ]
        ignore = []

        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.width, 4.0)
        XCTAssertEqual(config.borders.color, "#FFFFFF")
        XCTAssertEqual(config.rules.float, [])
        XCTAssertEqual(config.rules.ignore, [])
    }

    /// TOML-10: Boolean parsing variations.
    func testBooleanParsingVariations() throws {
        let toml = """
        [borders]
        enabled = true
        followSystemAXBorders = false

        [dwindle]
        smartSplit =   false   
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertTrue(config.borders.enabled)
        XCTAssertFalse(config.borders.followSystemAXBorders)
        XCTAssertFalse(config.dwindle.smartSplit)
    }

    /// TOML-11: Arbitrary section ordering.
    func testArbitrarySectionOrdering() throws {
        let toml = """
        [[hotkeys]]
        binding = "Option+1"
        action = "workspace_1"

        [rules]
        float = ["AppA"]

        [dwindle]
        innerGap = 15.0

        [borders]
        width = 5.0

        [[hotkeys]]
        binding = "Option+2"
        action = "workspace_2"
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.width, 5.0)
        XCTAssertEqual(config.dwindle.innerGap, 15.0)
        XCTAssertEqual(config.rules.float, ["AppA"])
        XCTAssertEqual(config.hotkeys.count, 2)
        XCTAssertEqual(config.hotkeys[0].action, "workspace_1")
        XCTAssertEqual(config.hotkeys[1].action, "workspace_2")
    }

    /// TOML-12: Default field fallbacks on partial omission.
    func testDefaultFieldFallbacksOnOmission() throws {
        let toml = """
        [borders]
        width = 4.0
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.width, 4.0)
        // Everything else retains defaults
        XCTAssertEqual(config.borders.enabled, OmniConfig.default.borders.enabled)
        XCTAssertEqual(config.borders.color, OmniConfig.default.borders.color)
        XCTAssertEqual(config.borders.radius, OmniConfig.default.borders.radius)
        XCTAssertEqual(config.dwindle, OmniConfig.default.dwindle)
        XCTAssertEqual(config.rules.float, OmniConfig.default.rules.float)
        XCTAssertEqual(config.hotkeys, OmniConfig.default.hotkeys)
    }

    /// TOML-13: Round-trip default configuration equality.
    func testRoundTripDefaultConfigEquality() throws {
        let original = OmniConfig.default
        let serialized = original.serialize()
        let parsed = try OmniConfig.parseThrowing(toml: serialized)
        XCTAssertEqual(parsed, original)
    }

    /// TOML-14: Round-trip custom config idempotency (C1 -> S1 -> C2 -> S2 -> C3).
    func testRoundTripCustomConfigIdempotency() throws {
        var custom = OmniConfig()
        custom.borders.width = 4.5
        custom.borders.color = "#FF00AA"
        custom.borders.radius = 18.0
        custom.dwindle.defaultSplitRatio = 1.3
        custom.dwindle.innerGap = 14.0
        custom.dwindle.outerGap = 18.0
        custom.dwindle.singleWindowMode = "fit"
        custom.rules.float = ["CustomFloat1", "CustomFloat2"]
        custom.rules.ignore = ["CustomIgnore1"]
        custom.rules.rules = [
            WindowRuleConfig(bundleID: "com.apple.test", titleRegex: ".*", floating: true, workspace: 3, ignore: false)
        ]
        custom.hotkeys = (1...20).map { i in
            HotkeyBinding(binding: "Option+\(i)", action: "action_\(i)")
        }

        let s1 = custom.serialize()
        let c2 = try OmniConfig.parseThrowing(toml: s1)
        XCTAssertEqual(custom, c2, "First deserialization must strictly match original config")

        let s2 = c2.serialize()
        let c3 = try OmniConfig.parseThrowing(toml: s2)
        XCTAssertEqual(c2, c3, "Second deserialization must strictly match first deserialization")
        XCTAssertEqual(s1, s2, "Serialization must be strictly idempotent")
    }

    /// TOML-15: Snake_case identifiers and property aliases.
    func testSnakeCaseAndAliases() throws {
        let toml = """
        [borders]
        rim_width = 3.5
        focused_color = "#33D17A"
        unfocused_color = "#112233"
        corner_radius = 8.0
        follow_system_ax_borders = true

        [dwindle]
        default_split_ratio = 1.15
        split_width_multiplier = 1.35
        min_aspect_ratio = 1.35
        smart_split = false
        inner_gaps = 9.0
        outer_gaps = 11.0
        single_window_mode = "tiled"
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.borders.rimWidth, 3.5)
        XCTAssertEqual(config.borders.borderWidth, 3.5)
        XCTAssertEqual(config.borders.width, 3.5)
        XCTAssertEqual(config.borders.focusedColor, "#33D17A")
        XCTAssertEqual(config.borders.activeColor, "#33D17A")
        XCTAssertEqual(config.borders.color, "#33D17A")
        XCTAssertEqual(config.borders.unfocusedColor, "#112233")
        XCTAssertEqual(config.borders.inactiveColor, "#112233")
        XCTAssertEqual(config.borders.cornerRadius, 8.0)
        XCTAssertEqual(config.borders.radius, 8.0)
        XCTAssertTrue(config.borders.followSystemAXBorders)

        XCTAssertEqual(config.dwindle.default_split_ratio, 1.15)
        XCTAssertEqual(config.dwindle.defaultSplitRatio, 1.15)
        XCTAssertEqual(config.dwindle.min_aspect_ratio, 1.35)
        XCTAssertEqual(config.dwindle.minAspectRatio, 1.35)
        XCTAssertEqual(config.dwindle.splitWidthMultiplier, 1.35)
        XCTAssertFalse(config.dwindle.smartSplit)
        XCTAssertEqual(config.dwindle.inner_gaps, 9.0)
        XCTAssertEqual(config.dwindle.innerGap, 9.0)
        XCTAssertEqual(config.dwindle.outer_gaps, 11.0)
        XCTAssertEqual(config.dwindle.outerGap, 11.0)
        XCTAssertEqual(config.dwindle.singleWindowMode, "tiled")
    }

    /// TOML-16: Window rules array of tables [[rules]].
    func testWindowRulesArrayOfTables() throws {
        let toml = """
        [rules]
        float = ["com.apple.finder"]
        ignore = ["Dock"]

        [[rules]]
        bundle_id = "com.apple.Safari"
        title_regex = "^Picture in Picture$"
        floating = true
        workspace = 2
        ignore = false

        [[rules]]
        bundle_id = "com.apple.mail"
        floating = false
        workspace = 1
        ignore = true
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.rules.rules.count, 2)

        let r1 = config.rules.rules[0]
        XCTAssertEqual(r1.bundleID, "com.apple.Safari")
        XCTAssertEqual(r1.titleRegex, "^Picture in Picture$")
        XCTAssertEqual(r1.floating, true)
        XCTAssertEqual(r1.workspace, 2)
        XCTAssertEqual(r1.ignore, false)

        let r2 = config.rules.rules[1]
        XCTAssertEqual(r2.bundleID, "com.apple.mail")
        XCTAssertNil(r2.titleRegex)
        XCTAssertEqual(r2.floating, false)
        XCTAssertEqual(r2.workspace, 1)
        XCTAssertEqual(r2.ignore, true)

        XCTAssertTrue(config.rules.allFloatingBundleIDs.contains("com.apple.Safari"))
        XCTAssertTrue(config.rules.allFloatingBundleIDs.contains("com.apple.finder"))
        XCTAssertTrue(config.rules.allIgnoredNames.contains("com.apple.mail"))
        XCTAssertTrue(config.rules.allIgnoredNames.contains("Dock"))
    }

    /// TOML-17: Hotkeys array of tables [[hotkeys]] with discrete fields.
    func testHotkeysArrayOfTables() throws {
        let toml = """
        [[hotkeys]]
        key = "Left Arrow"
        modifiers = ["Option", "Shift"]
        action = "swap_left"

        [[hotkeys]]
        binding = "Command+Space"
        action = "toggle_overview"
        args = ["arg1", "arg2"]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        XCTAssertEqual(config.hotkeys.count, 2)

        XCTAssertEqual(config.hotkeys[0].action, "swap_left")
        XCTAssertEqual(config.hotkeys[0].binding, "Option+Shift+Left Arrow")
        XCTAssertEqual(config.hotkeys[0].key, "Left Arrow")
        XCTAssertEqual(config.hotkeys[0].modifiers, ["Option", "Shift"])

        XCTAssertEqual(config.hotkeys[1].action, "toggle_overview")
        XCTAssertEqual(config.hotkeys[1].binding, "Command+Space")
        XCTAssertEqual(config.hotkeys[1].args, ["arg1", "arg2"])
    }
}
