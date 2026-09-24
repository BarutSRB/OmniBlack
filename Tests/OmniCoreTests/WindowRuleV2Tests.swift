import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore M3: WindowRuleV2 & WindowRuleV2Engine Suite", .serialized)
struct WindowRuleV2Tests: Sendable {

    // =========================================================================
    // MARK: - 1. BorderColors Parsing
    // =========================================================================

    @Test("BorderColors: Hex string parsing with active and inactive colors")
    func testBorderColorsHexParsing() {
        // Standard 6-digit RGB (with implied full alpha 0xFF)
        let c1 = BorderColors(hex: "#33D17A")
        #expect(c1 != nil)
        #expect(c1?.active == 0xFF33D17A)
        #expect(c1?.inactive == nil)

        // 8-digit ARGB
        let c2 = BorderColors(hex: "0x80FF0000")
        #expect(c2 != nil)
        #expect(c2?.active == 0x80FF0000)

        // Active and inactive pair
        let c3 = BorderColors(hex: "#112233 #445566")
        #expect(c3 != nil)
        #expect(c3?.active == 0xFF112233)
        #expect(c3?.inactive == 0xFF445566)

        // Invalid hex
        #expect(BorderColors(hex: "not-a-color") == nil)
        #expect(BorderColors(hex: "") == nil)
    }

    // =========================================================================
    // MARK: - 2. WindowRuleV2Parser Grammar & Tokenization
    // =========================================================================

    @Test("WindowRuleV2Parser: Parse float and tile rules")
    func testParseFloatAndTile() {
        // Without prefix
        let r1 = WindowRuleV2Parser.parse(ruleString: "float, class:^com\\.apple\\.Terminal$")
        #expect(r1 != nil)
        #expect(r1?.effects.floating == true)
        #expect(r1?.criteria.appID == "^com\\.apple\\.Terminal$")

        // With prefix "windowrulev2 ="
        let r2 = WindowRuleV2Parser.parse(ruleString: "windowrulev2 = tile, appname:Kitty")
        #expect(r2 != nil)
        #expect(r2?.effects.floating == false)
        #expect(r2?.criteria.appName == "Kitty")
    }

    @Test("WindowRuleV2Parser: Parse workspace and special workspace targets")
    func testParseWorkspaceRules() {
        let r1 = WindowRuleV2Parser.parse(ruleString: "workspace special:scratch, class:^org\\.alacritty$")
        #expect(r1 != nil)
        #expect(r1?.effects.workspace == "special:scratch")
        #expect(r1?.criteria.appID == "^org\\.alacritty$")

        let r2 = WindowRuleV2Parser.parse(ruleString: "workspace 3, title:^Slack.*$")
        #expect(r2 != nil)
        #expect(r2?.effects.workspace == "3")
        #expect(r2?.criteria.title == "^Slack.*$")
    }

    @Test("WindowRuleV2Parser: Parse geometry effects (size, move, center)")
    func testParseGeometryEffects() {
        let rule = WindowRuleV2Parser.parse(ruleString: "size 1200 800, move 150 250, center, class:^com\\.apple\\.Safari$")
        #expect(rule != nil)
        #expect(rule?.effects.size == CGSize(width: 1200, height: 800))
        #expect(rule?.effects.position == CGPoint(x: 150, y: 250))
        #expect(rule?.effects.center == true)
        #expect(rule?.criteria.appID == "^com\\.apple\\.Safari$")
    }

    @Test("WindowRuleV2Parser: Parse animation, opacity, and column width")
    func testParseAnimationAndVisualEffects() {
        let r1 = WindowRuleV2Parser.parse(ruleString: "animation popin 75%, opacity 0.95 0.8, class:^Code$")
        #expect(r1 != nil)
        #expect(r1?.effects.animationStyle == .popin(minPercent: 0.75))
        #expect(r1?.effects.opacity == 0.95)
        #expect(r1?.effects.inactiveOpacity == 0.8)

        let r2 = WindowRuleV2Parser.parse(ruleString: "column_width 1/2, app_name:Finder")
        #expect(r2 != nil)
        #expect(r2?.effects.columnWidth == .presetOneHalf)
    }

    @Test("WindowRuleV2Parser: Parse borders, tags, and ignore")
    func testParseBordersTagsIgnore() {
        let r1 = WindowRuleV2Parser.parse(ruleString: "border_width 3.5, border_color #FF0000, tag dev, class:^iTerm2$")
        #expect(r1 != nil)
        #expect(r1?.effects.borderWidth == 3.5)
        #expect(r1?.effects.borderColor?.active == 0xFFFF0000)
        #expect(r1?.effects.tag == "dev")

        let r2 = WindowRuleV2Parser.parse(ruleString: "ignore, title:^Picture-in-Picture$")
        #expect(r2 != nil)
        #expect(r2?.effects.ignore == true)
        #expect(r2?.criteria.title == "^Picture-in-Picture$")
    }

    @Test("WindowRuleV2Parser: Handles quoted values with embedded commas and spaces")
    func testParseQuotedValues() {
        let rule = WindowRuleV2Parser.parse(ruleString: "float, title:\"Document, Page 1 - Safari\", class:'com.apple.Safari'")
        #expect(rule != nil)
        #expect(rule?.effects.floating == true)
        #expect(rule?.criteria.title == "Document, Page 1 - Safari")
        #expect(rule?.criteria.appID == "com.apple.Safari")
    }

    // =========================================================================
    // MARK: - 3. WindowRuleV2Engine Criteria Matching & Regex Caching
    // =========================================================================

    @Test("WindowRuleV2Engine: Matches regex criteria accurately")
    func testEngineMatchingCriteria() {
        let engine = WindowRuleV2Engine()
        engine.parseAndAddRule(string: "float, class:^com\\.apple\\.Terminal$")
        engine.parseAndAddRule(string: "workspace special:music, title:^Spotify.*$")
        engine.parseAndAddRule(string: "opacity 0.9, isfloating:true")

        // Test Terminal: matches appID -> floating
        let fx1 = engine.evaluate(appID: "com.apple.Terminal", appName: "Terminal", title: "bash")
        #expect(fx1.floating == true)
        #expect(fx1.workspace == nil)

        // Test Spotify: matches title -> special:music
        let fx2 = engine.evaluate(appID: "com.spotify.client", appName: "Spotify", title: "Spotify Free")
        #expect(fx2.workspace == "special:music")
        #expect(fx2.floating == nil)

        // Test floating match: isFloating: true -> opacity 0.9
        let fx3 = engine.evaluate(appID: "com.example.other", appName: "Other", title: "Window", isFloating: true)
        #expect(fx3.opacity == 0.9)
    }

    @Test("WindowRuleV2Engine: Sequential overriding of effects")
    func testEngineSequentialOverrides() {
        let engine = WindowRuleV2Engine()

        // General rule for all Terminal windows
        engine.parseAndAddRule(string: "float, opacity 0.8, class:^com\\.apple\\.Terminal$")
        // Specific rule for server admin terminals
        engine.parseAndAddRule(string: "opacity 1.0, title:.*production.*, class:^com\\.apple\\.Terminal$")

        // Normal terminal gets float and 0.8 opacity
        let fxNormal = engine.evaluate(appID: "com.apple.Terminal", appName: "Terminal", title: "local bash")
        #expect(fxNormal.floating == true)
        #expect(fxNormal.opacity == 0.8)

        // Production terminal gets float (from rule 1) and 1.0 opacity (overridden by rule 2)
        let fxProd = engine.evaluate(appID: "com.apple.Terminal", appName: "Terminal", title: "ssh to production")
        #expect(fxProd.floating == true)
        #expect(fxProd.opacity == 1.0)
    }

    @Test("WindowRuleV2Engine: Rule removal and clearing")
    func testEngineRuleManagement() {
        let engine = WindowRuleV2Engine()
        let r1 = engine.parseAndAddRule(string: "float, class:^test$")!
        #expect(engine.allRules().count == 1)

        let fxBefore = engine.evaluate(appID: "test")
        #expect(fxBefore.floating == true)

        engine.removeRule(id: r1.id)
        #expect(engine.allRules().isEmpty)

        let fxAfter = engine.evaluate(appID: "test")
        #expect(fxAfter.floating == nil)

        engine.parseAndAddRule(string: "float, class:^a$")
        engine.parseAndAddRule(string: "tile, class:^b$")
        #expect(engine.allRules().count == 2)
        engine.removeAllRules()
        #expect(engine.allRules().isEmpty)
    }

    @Test("WindowRuleV2Engine: Concurrent evaluation safety under strict concurrency")
    func testEngineConcurrentEvaluation() async {
        let engine = WindowRuleV2Engine()
        engine.parseAndAddRule(string: "float, class:^com\\.worker\\..*$")
        engine.parseAndAddRule(string: "opacity 0.85, title:.*Task.*")

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<100 {
                group.addTask {
                    let fx = engine.evaluate(
                        appID: "com.worker.job\(i % 5)",
                        appName: "Worker",
                        title: "Processing Task \(i)"
                    )
                    #expect(fx.floating == true)
                    #expect(fx.opacity == 0.85)
                }
            }
        }
    }
}
