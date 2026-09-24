import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore M3: OmniConfig Niri & WindowRuleV2 TOML Suite", .serialized)
struct OmniConfigM3Tests: Sendable {

    // =========================================================================
    // MARK: - 1. Niri TOML Parsing & Settings Parity
    // =========================================================================

    @Test("OmniConfig M3: Parse [niri] table with custom parameters")
    func testParseNiriConfig() throws {
        let toml = """
        [borders]
        enabled = true

        [niri]
        gap = 14.0
        default_column_width = "1/3"
        center_focused_column = "always"
        window_inset = 6.0
        preset_column_widths = ["1/3", "1/2", "2/3", "1.0"]

        [rules]
        float = []
        ignore = []
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        #expect(config.niri.gap == 14.0)
        #expect(config.niri.defaultColumnWidth == .presetOneThird)
        #expect(config.niri.centerFocusedColumn == .always)
        #expect(config.niri.windowInset == 6.0)
        #expect(config.niri.presetColumnWidths.count == 4)
        #expect(config.niri.presetColumnWidths[0] == .presetOneThird)
        #expect(config.niri.presetColumnWidths[1] == .presetOneHalf)
        #expect(config.niri.presetColumnWidths[2] == .presetTwoThirds)
        #expect(config.niri.presetColumnWidths[3] == .presetFull)

        let settings = config.niri.toNiriSettings()
        #expect(settings.gap == 14.0)
        #expect(settings.defaultWidth == .presetOneThird)
        #expect(settings.centerMode == .always)
        #expect(settings.windowInset == 6.0)
    }

    // =========================================================================
    // MARK: - 2. windowrulev2 = [...] String Array Parsing
    // =========================================================================

    @Test("OmniConfig M3: Parse windowrulev2 string arrays")
    func testParseWindowRuleV2Strings() throws {
        let toml = """
        [borders]
        enabled = true

        [rules]
        float = ["com.apple.calculator"]
        ignore = ["Dock"]

        windowrulev2 = [
            "float, class:^com\\\\.apple\\\\.Terminal$",
            "workspace special:term, class:^kitty$",
            "opacity 0.9 0.7, class:^org\\\\.alacritty$"
        ]
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        #expect(config.rules.windowRuleV2Strings.count == 3)
        #expect(config.rules.rulesV2.count == 3)

        let r1 = config.rules.rulesV2[0]
        #expect(r1.effects.floating == true)
        #expect(r1.criteria.appID == "^com\\.apple\\.Terminal$")

        let r2 = config.rules.rulesV2[1]
        #expect(r2.effects.workspace == "special:term")
        #expect(r2.criteria.appID == "^kitty$")

        let r3 = config.rules.rulesV2[2]
        #expect(r3.effects.opacity == 0.9)
        #expect(r3.effects.inactiveOpacity == 0.7)
        #expect(r3.criteria.appID == "^org\\.alacritty$")
    }

    // =========================================================================
    // MARK: - 3. [[rules.v2]] Table Array Parsing
    // =========================================================================

    @Test("OmniConfig M3: Parse [[rules.v2]] structured table arrays")
    func testParseStructuredRulesV2() throws {
        let toml = """
        [borders]
        enabled = true

        [rules]
        float = []
        ignore = []

        [[rules.v2]]
        bundle_id = "com.apple.Safari"
        title = ".*YouTube.*"
        floating = true
        size = [1280.0, 720.0]
        position = [100.0, 100.0]
        center = true
        animation_style = "popin 80%"
        opacity = 0.95
        inactive_opacity = 0.8
        border_width = 3.0
        tag = "media"
        """

        let config = try OmniConfig.parseThrowing(toml: toml)
        #expect(config.rules.rulesV2.count == 1)

        let rule = config.rules.rulesV2[0]
        #expect(rule.criteria.appID == "com.apple.Safari")
        #expect(rule.criteria.title == ".*YouTube.*")
        #expect(rule.effects.floating == true)
        #expect(rule.effects.size == CGSize(width: 1280.0, height: 720.0))
        #expect(rule.effects.position == CGPoint(x: 100.0, y: 100.0))
        #expect(rule.effects.center == true)
        #expect(rule.effects.animationStyle == .popin(minPercent: 0.8))
        #expect(rule.effects.opacity == 0.95)
        #expect(rule.effects.inactiveOpacity == 0.8)
        #expect(rule.effects.borderWidth == 3.0)
        #expect(rule.effects.tag == "media")
    }

    // =========================================================================
    // MARK: - 4. Serialization & Roundtrip
    // =========================================================================

    @Test("OmniConfig M3: Full serialize and parse roundtrip preserves M3 configurations")
    func testSerializeAndParseRoundtrip() throws {
        var original = OmniConfig.default
        original.niri.gap = 12.0
        original.niri.defaultColumnWidth = .presetOneThird
        original.niri.centerFocusedColumn = .always
        original.niri.windowInset = 4.0

        original.rules.windowRuleV2Strings = [
            "float, class:^com.apple.Terminal$",
            "workspace special:notes, class:^org.notes$"
        ]

        let serialized = original.serialize()
        #expect(serialized.contains("[niri]"))
        #expect(serialized.contains("gap = 12.0"))
        #expect(serialized.contains("windowrulev2 = ["))

        let parsed = try OmniConfig.parseThrowing(toml: serialized)
        #expect(parsed.niri.gap == original.niri.gap)
        #expect(parsed.niri.defaultColumnWidth == original.niri.defaultColumnWidth)
        #expect(parsed.niri.centerFocusedColumn == original.niri.centerFocusedColumn)
        #expect(parsed.niri.windowInset == original.niri.windowInset)
        #expect(parsed.rules.windowRuleV2Strings == original.rules.windowRuleV2Strings)
    }

    // =========================================================================
    // MARK: - 5. Backward Compatibility Without M3 Sections
    // =========================================================================

    @Test("OmniConfig M3: Backward compatibility defaults when [niri] or rules.v2 omitted")
    func testBackwardCompatibilityDefaults() throws {
        let minimalTOML = """
        [borders]
        enabled = true
        width = 2.0

        [rules]
        float = ["com.apple.calculator"]
        ignore = ["Dock"]
        """

        let config = try OmniConfig.parseThrowing(toml: minimalTOML)
        #expect(config.borders.enabled == true)
        #expect(config.borders.width == 2.0)
        #expect(config.niri.gap == 8.0)
        #expect(config.niri.defaultColumnWidth == .presetOneHalf)
        #expect(config.rules.rulesV2.isEmpty)
        #expect(config.rules.windowRuleV2Strings.isEmpty)
    }
}
