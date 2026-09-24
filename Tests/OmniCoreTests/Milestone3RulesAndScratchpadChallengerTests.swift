import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M3 Challenger: Rules, Scratchpad & TOML Deep Stress", .serialized)
struct Milestone3RulesAndScratchpadChallengerTests: Sendable {

    // =========================================================================
    // MARK: - 1. WindowRuleV2Engine: Pathological Regex & Edge Cases
    // =========================================================================

    @Test("Challenger Regex: Complex lookaheads, alternates, and evil backtracking patterns survive boundedly")
    func testComplexAndPathologicalRegexPatterns() {
        let engine = WindowRuleV2Engine()

        // 1. Complex valid regex patterns
        engine.parseAndAddRule(string: "float, class:^(?!.*(Private|Incognito)).*Safari$")
        engine.parseAndAddRule(string: "workspace special:term, appname:^(Terminal|iTerm2|kitty|Alacritty|wezterm)$")
        engine.parseAndAddRule(string: "size 1000 700, title:^(?:\\[[a-zA-Z0-9_-]+\\]\\s+)?(?:Edit|View)\\s+-\\s+.*$")

        // 2. Potentially catastrophic backtracking patterns (nested quantifiers)
        engine.parseAndAddRule(string: "tag backtrack1, title:^(a+)+$")
        engine.parseAndAddRule(string: "tag backtrack2, title:^(([a-zA-Z])+)+$")
        engine.parseAndAddRule(string: "tag backtrack3, title:(x+x+)+y")

        // Non-matching pathological strings designed to trigger backtracking
        let nonMatchingA = String(repeating: "a", count: 18) + "!"
        let nonMatchingAlpha = "AbCdEfGhIjKlMnOpQr" + "1!"
        let nonMatchingX = String(repeating: "x", count: 16)

        let start = ContinuousClock.now

        // Evaluate against evil targets
        let e1 = engine.evaluate(title: nonMatchingA)
        #expect(e1.tag != "backtrack1", "Pathological string should not match evil regex")

        let e2 = engine.evaluate(title: nonMatchingAlpha)
        #expect(e2.tag != "backtrack2", "Pathological alpha string should not match evil regex")

        let e3 = engine.evaluate(title: nonMatchingX)
        #expect(e3.tag != "backtrack3", "Pathological x string should not match evil regex")

        let elapsed = start.duration(to: .now)
        #expect(elapsed < .seconds(5), "Catastrophic backtracking evaluation must finish within bounded 5s limit")

        // Matching evaluation on complex patterns
        let matchEffects = engine.evaluate(
            appID: "com.apple.Safari",
            appName: "kitty",
            title: "[main] Edit - Document.swift"
        )
        #expect(matchEffects.floating == true)
        #expect(matchEffects.workspace == "special:term")
        #expect(matchEffects.size == CGSize(width: 1000, height: 700))
    }

    @Test("Challenger Regex: Malformed and invalid regex patterns do not crash engine and fallback gracefully")
    func testMalformedAndInvalidRegexSyntaxGracefulFallback() {
        let engine = WindowRuleV2Engine()

        // Invalid regex patterns: unclosed brackets, unclosed groups, leading quantifiers, bad escapes
        let malformedPatterns = [
            "[a-z",           // unclosed character class
            "(unclosed",      // unclosed group
            "*dangling",      // quantifier without preceding token
            "?+invalid",      // multiple quantifiers
            "(?<=",           // incomplete lookbehind
            "trailing\\",     // trailing backslash
            "(?P<name",       // malformed named group
            "["               // lone bracket
        ]

        for (idx, pattern) in malformedPatterns.enumerated() {
            let ruleStr = "float, tag bad_\(idx), class:\(pattern)"
            let rule = engine.parseAndAddRule(string: ruleStr)
            #expect(rule != nil, "Parser should accept rule string with raw criteria")
        }

        // Test that evaluations with various target strings execute safely without throwing or crashing
        let testTargets = ["test", "[a-z", "(unclosed", "*dangling", "trailing\\", "", "any_target_app"]

        for target in testTargets {
            let effects = engine.evaluate(appID: target)
            // Should execute gracefully; either matching fallback substring or not matching
            _ = effects
        }

        #expect(engine.allRules().count == malformedPatterns.count)
    }

    @Test("Challenger Performance: Engine processes 10,000 window evaluations per second under loaded ruleset")
    func testHighThroughput10kWindowEvaluationsPerSecond() {
        let engine = WindowRuleV2Engine()

        // Configure 30 diverse rules
        let ruleStrings = [
            "float, size 800 600, class:^com\\.apple\\.Terminal$",
            "float, size 900 650, class:^com\\.apple\\.finder$",
            "workspace 1, class:^com\\.apple\\.Safari$",
            "workspace 2, class:^com\\.google\\.Chrome$",
            "workspace 3, class:^org\\.mozilla\\.firefox$",
            "float, appname:^Calculator$",
            "float, appname:^System Settings$",
            "center, class:^com\\.apple\\.Preview$",
            "workspace special:term, appname:^kitty$",
            "workspace special:term, appname:^alacritty$",
            "workspace special:notes, class:^com\\.apple\\.Notes$",
            "workspace special:chat, class:^com\\.tinyspeck\\.slackmacgap$",
            "workspace special:music, class:^com\\.spotify\\.client$",
            "opacity 0.95 0.85, class:^com\\.microsoft\\.VSCode$",
            "opacity 0.90 0.80, class:^com\\.sublimetext\\.",
            "column_width 1/2, class:^org\\.videolan\\.vlc$",
            "column_width 2/3, title:.*Document.*",
            "border_width 3.0, border_color #33D17A, class:^com\\.apple\\.dt\\.Xcode$",
            "no_anim, title:^Picture[- ]in[- ]Picture$",
            "animation popin 80%, title:^QuickLook$",
            "split_ratio 1.3, class:^com\\.figma\\.Desktop$",
            "tag dev, class:^dev\\.zed\\.Zed$",
            "tag terminal, appname:^iTerm2$",
            "tag browser, class:^company\\.thebrowser\\.Browser$",
            "ignore, class:^com\\.apple\\.notificationcenterui$",
            "float, isfloating:1, class:^com\\.apple\\.",
            "tile, isfullscreen:1, class:^com\\.apple\\.",
            "border_color #FF5555, onworkspace:special:term",
            "no_border, onworkspace:special:music",
            "opacity 1.0, tag dev"
        ]

        for str in ruleStrings {
            let r = engine.parseAndAddRule(string: str)
            #expect(r != nil, "Rule should parse: \(str)")
        }

        #expect(engine.allRules().count == 30)

        // Generate 10,000 diverse window query tuples
        struct WindowQuery: Sendable {
            let appID: String
            let appName: String
            let title: String
            let isFloating: Bool
            let isFullscreen: Bool
            let workspace: String
            let tag: String?
        }

        let appIDs = [
            "com.apple.Terminal", "com.apple.Safari", "com.google.Chrome",
            "com.microsoft.VSCode", "com.apple.finder", "com.apple.dt.Xcode",
            "org.alacritty", "com.spotify.client", "unknown.app.foo", "com.apple.Preview"
        ]
        let appNames = ["Terminal", "Safari", "Google Chrome", "Code", "Finder", "Xcode", "alacritty", "Spotify", "FooApp", "Preview"]
        let titles = ["Terminal — bash", "GitHub: Where the world builds software", "OmniBlack — WindowRuleV2Engine.swift", "Document 1", "Picture in Picture", "Home", "Track 4", "Random Title"]
        let workspaces = ["1", "2", "3", "special:term", "special:music", "special:chat"]

        var queries: [WindowQuery] = []
        queries.reserveCapacity(10_000)

        for i in 0..<10_000 {
            queries.append(WindowQuery(
                appID: appIDs[i % appIDs.count],
                appName: appNames[i % appNames.count],
                title: titles[i % titles.count],
                isFloating: (i % 3 == 0),
                isFullscreen: (i % 7 == 0),
                workspace: workspaces[i % workspaces.count],
                tag: (i % 5 == 0) ? "dev" : nil
            ))
        }

        // Benchmark evaluation of 10,000 queries
        let clock = ContinuousClock()
        let startTime = clock.now

        var matchCount = 0
        for q in queries {
            let eff = engine.evaluate(
                appID: q.appID,
                appName: q.appName,
                title: q.title,
                initialTitle: nil,
                isFloating: q.isFloating,
                isFullscreen: q.isFullscreen,
                workspace: q.workspace,
                tag: q.tag
            )
            if eff.floating != nil || eff.workspace != nil || eff.opacity != nil || eff.tag != nil {
                matchCount += 1
            }
        }

        let duration = clock.now - startTime
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
        let evalsPerSecond = Double(queries.count) / max(seconds, 0.000001)

        print("[Milestone 3 Benchmark] Evaluated \(queries.count) windows in \(String(format: "%.4f", seconds))s -> \(String(format: "%.0f", evalsPerSecond)) evals/sec (matches: \(matchCount))")

        #expect(duration < .seconds(1.0), "10,000 window evaluations must complete in under 1.0 second (requirement: >= 10,000 evals/sec)")
        #expect(evalsPerSecond >= 10_000, "Throughput must be at least 10,000 evals/sec")
        #expect(matchCount > 0, "Evaluations must produce non-trivial matches")
    }

    @Test("Challenger Precedence: Sequential rule merging overrides specific properties and preserves non-overridden")
    func testSequentialRuleOverridePrecedence() {
        let engine = WindowRuleV2Engine()

        // Rule 1: base layout
        engine.parseAndAddRule(string: "float, workspace special:scratch, size 600 400, opacity 0.7, class:^com\\.apple\\.Terminal$")

        // Rule 2: resize and inactive opacity
        engine.parseAndAddRule(string: "size 800 600, border_width 2.5, class:^com\\.apple\\.Terminal$")

        // Rule 3: move to workspace 3 and set border color
        engine.parseAndAddRule(string: "workspace 3, border_color #00FF00, class:^com\\.apple\\.Terminal$")

        // Rule 4: column width and animation
        engine.parseAndAddRule(string: "column_width 1/2, animation popin 70%, class:^com\\.apple\\.Terminal$")

        // Rule 5: active opacity and tag override
        engine.parseAndAddRule(string: "opacity 0.95 0.60, tag custom_terminal, class:^com\\.apple\\.Terminal$")

        let effects = engine.evaluate(appID: "com.apple.Terminal")

        // Assert that later rules overwrote earlier ones, while earlier un-overwritten properties survived
        #expect(effects.floating == true, "Rule 1 float preserved")
        #expect(effects.workspace == "3", "Rule 3 workspace overridden from special:scratch")
        #expect(effects.size == CGSize(width: 800, height: 600), "Rule 2 size overridden from 600x400")
        #expect(effects.borderWidth == 2.5, "Rule 2 border width applied")
        #expect(effects.borderColor?.active == 0xFF00FF00, "Rule 3 border color applied")
        #expect(effects.columnWidth == .presetOneHalf, "Rule 4 column width applied")
        #expect(effects.animationStyle == .popin(minPercent: 0.7), "Rule 4 animation applied")
        #expect(effects.opacity == 0.95, "Rule 5 opacity overridden from 0.7")
        #expect(effects.inactiveOpacity == 0.60, "Rule 5 inactive opacity applied")
        #expect(effects.tag == "custom_terminal", "Rule 5 tag applied")
    }

    @Test("Challenger Concurrency: Concurrent rule additions, removals, and evaluations under strict concurrency")
    func testConcurrentRuleMutationAndEvaluationStress() async throws {
        let engine = WindowRuleV2Engine()

        // Populate base rules
        for i in 0..<10 {
            engine.parseAndAddRule(string: "float, size 800 \(500 + i * 10), class:^com\\.test\\.app\(i)$")
        }

        let iterations = 100

        try await withThrowingTaskGroup(of: Void.self) { group in
            // Reader tasks
            for _ in 0..<10 {
                group.addTask {
                    for iter in 0..<iterations {
                        let appID = "com.test.app\(iter % 15)"
                        let eff = engine.evaluate(appID: appID, title: "Title \(iter)")
                        if iter % 20 == 0 {
                            _ = eff.size
                        }
                    }
                }
            }

            // Writer tasks adding and removing rules
            for w in 0..<10 {
                group.addTask {
                    for iter in 0..<iterations {
                        if iter % 2 == 0 {
                            let r = engine.parseAndAddRule(string: "workspace special:dyn\(w), tag task_\(w), class:^com\\.dyn\\.task\(w)_iter\(iter)$")
                            if let id = r?.id, iter % 4 == 0 {
                                engine.removeRule(id: id)
                            }
                        } else {
                            _ = engine.allRules()
                        }
                    }
                }
            }

            try await group.waitForAll()
        }

        #expect(engine.allRules().count >= 10, "Base rules should remain intact or plus remaining dynamic rules")
    }

    // =========================================================================
    // MARK: - 2. SpecialWorkspaceManager: Multi-Monitor & Concurrency
    // =========================================================================

    @Test("Challenger Scratchpad: Global exclusivity across multiple monitors with seamless migrations")
    func testMultiMonitorExclusivityAndDisplayMigration() {
        let mgr = SpecialWorkspaceManager()
        let wid1: WindowID = 5001
        let wid2: WindowID = 5002

        mgr.addWindow(wid1, toSpecial: "term")
        mgr.addWindow(wid2, toSpecial: "term")
        mgr.setWindowLastFocused(wid2, inSpecial: "term")

        let display1: CGDirectDisplayID = 1 // Main (0, 0)
        let display2: CGDirectDisplayID = 2 // Right (1920, 0)
        let display3: CGDirectDisplayID = 3 // Left (-1920, 0)

        // 1. Open on Display 1
        let t1 = mgr.toggleSpecialWorkspace(name: "term", on: display1, currentlyFocused: 100)
        guard case .open(let name1, let wids1, let d1) = t1.action else {
            Issue.record("Expected open on display 1")
            return
        }
        #expect(name1 == "special:term")
        #expect(wids1.count == 2)
        #expect(d1 == display1)
        #expect(t1.windowToFocus == wid2)
        #expect(mgr.activeSpecialWorkspace(for: display1) == "special:term")
        #expect(mgr.activeSpecialWorkspace(for: display2) == nil)
        #expect(mgr.activeSpecialWorkspace(for: display3) == nil)

        // 2. Toggle same scratchpad on Display 2 -> MUST MIGRATE from Display 1 to Display 2
        let t2 = mgr.toggleSpecialWorkspace(name: "term", on: display2, currentlyFocused: 200)
        guard case .migrate(let name2, let wids2, let from2, let to2) = t2.action else {
            Issue.record("Expected migrate from display 1 to 2")
            return
        }
        #expect(name2 == "special:term")
        #expect(wids2.count == 2)
        #expect(from2 == display1)
        #expect(to2 == display2)
        #expect(t2.windowToFocus == wid2)
        #expect(mgr.activeSpecialWorkspace(for: display1) == nil, "Display 1 must no longer host special:term")
        #expect(mgr.activeSpecialWorkspace(for: display2) == "special:term", "Display 2 must host special:term")
        #expect(mgr.activeSpecialWorkspace(for: display3) == nil)

        // 3. Toggle same scratchpad on Display 3 -> MUST MIGRATE from Display 2 to Display 3
        let t3 = mgr.toggleSpecialWorkspace(name: "term", on: display3, currentlyFocused: 300)
        guard case .migrate(let name3, let wids3, let from3, let to3) = t3.action else {
            Issue.record("Expected migrate from display 2 to 3")
            return
        }
        #expect(name3 == "special:term")
        #expect(wids3.count == 2)
        #expect(from3 == display2)
        #expect(to3 == display3)
        #expect(mgr.activeSpecialWorkspace(for: display1) == nil)
        #expect(mgr.activeSpecialWorkspace(for: display2) == nil)
        #expect(mgr.activeSpecialWorkspace(for: display3) == "special:term")

        // 4. Toggle on Display 3 again -> MUST CLOSE
        let t4 = mgr.toggleSpecialWorkspace(name: "term", on: display3, currentlyFocused: wid2)
        guard case .close(let name4, let wids4, let d4) = t4.action else {
            Issue.record("Expected close on display 3")
            return
        }
        #expect(name4 == "special:term")
        #expect(wids4.count == 2)
        #expect(d4 == display3)
        #expect(t4.windowToFocus == 300, "Should restore normal window focused prior to migration")
        #expect(mgr.activeSpecialWorkspace(for: display3) == nil)
    }

    @Test("Challenger Scratchpad: High-concurrency multi-monitor toggles preserve uniqueness invariant")
    func testConcurrentScratchpadTogglesMultiDisplayStress() async throws {
        let mgr = SpecialWorkspaceManager()
        let specialNames = ["term", "music", "notes", "chat"]

        for (idx, name) in specialNames.enumerated() {
            mgr.addWindow(WindowID(6000 + idx * 10 + 1), toSpecial: name)
            mgr.addWindow(WindowID(6000 + idx * 10 + 2), toSpecial: name)
        }

        let displays: [CGDirectDisplayID] = [1, 2, 3, 4]
        let taskCount = 20
        let iterations = 80

        try await withThrowingTaskGroup(of: Void.self) { group in
            for t in 0..<taskCount {
                group.addTask {
                    for i in 0..<iterations {
                        let name = specialNames[(t + i) % specialNames.count]
                        let display = displays[(t + i * 3) % displays.count]
                        let focused = WindowID(100 + (t * 10) + (i % 10))

                        let transition = mgr.toggleSpecialWorkspace(
                            name: name,
                            on: display,
                            currentlyFocused: focused
                        )
                        _ = transition.action

                        // Spot-check invariant after operation
                        let active = mgr.allActiveSpecialWorkspaces()
                        var seenNames = Set<String>()
                        for (_, activeName) in active {
                            #expect(!seenNames.contains(activeName), "No two displays may host the same special workspace concurrently!")
                            seenNames.insert(activeName)
                        }
                    }
                }
            }

            try await group.waitForAll()
        }

        // Final invariant verification
        let finalActive = mgr.allActiveSpecialWorkspaces()
        var finalSeen = Set<String>()
        for (d, name) in finalActive {
            #expect(!finalSeen.contains(name), "Special workspace \(name) is duplicated across displays")
            finalSeen.insert(name)
            #expect(mgr.activeSpecialWorkspace(for: d) == name)
        }
    }

    @Test("Challenger Scratchpad: Multi-monitor display migration geometry math and center clamping")
    func testDisplayMigrationRectMathAdversarialBounds() {
        // Display 1: Primary display at (0, 0)
        let disp1 = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        // Display 2: Secondary display to the left with negative coordinate origin
        let disp2 = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        // Display 3: Smaller 4:3 display
        let disp3 = CGRect(x: 1920, y: 0, width: 1280, height: 1024)

        // Case 1: Standard centered window migration to negative-origin display
        let win1 = CGRect(x: 360, y: 140, width: 1200, height: 800)
        let migrated1 = SpecialWorkspaceManager.migrateRect(rect: win1, from: disp1, to: disp2)
        #expect(migrated1.origin.x == win1.origin.x - 1920)
        #expect(migrated1.origin.y == win1.origin.y - 200)
        #expect(migrated1.width == 1200)
        #expect(migrated1.height == 800)
        #expect(disp2.contains(CGPoint(x: migrated1.midX, y: migrated1.midY)))

        // Case 2: Window whose center falls out of bounds of target display -> Re-centered
        let win2 = CGRect(x: 1700, y: 900, width: 400, height: 300) // Near bottom-right edge of disp1
        let migrated2 = SpecialWorkspaceManager.migrateRect(rect: win2, from: disp1, to: disp3)
        // On disp3 (width 1280, height 1024), deltaX = 1920, deltaY = 0
        // Window would be at x = 1700 + 1920 = 3620, but disp3 only extends to 1920 + 1280 = 3200!
        // So midX would be 3820, out of disp3. It MUST be recentered inside disp3!
        #expect(disp3.contains(CGPoint(x: migrated2.midX, y: migrated2.midY)), "Window must be recentered within target display")
        #expect(migrated2.origin.x == disp3.origin.x + (disp3.width - migrated2.width) / 2.0)
        #expect(migrated2.origin.y == disp3.origin.y + (disp3.height - migrated2.height) / 2.0)

        // Case 3: Window larger than target display -> Clamped to display dimensions
        let oversizedWin = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let migrated3 = SpecialWorkspaceManager.migrateRect(rect: oversizedWin, from: disp1, to: disp3)
        #expect(migrated3.width == disp3.width, "Width should be clamped to target display width")
        #expect(migrated3.height == disp3.height, "Height should be clamped to target display height")
        #expect(disp3.contains(CGPoint(x: migrated3.midX, y: migrated3.midY)))
    }

    @Test("Challenger Scratchpad: Window removal, autoclose-on-empty, and focus restoration")
    func testFocusRestorationAndAutocloseBehavior() {
        let mgr = SpecialWorkspaceManager()
        let widA: WindowID = 7001
        let widB: WindowID = 7002

        mgr.addWindow(widA, toSpecial: "scratch")
        mgr.addWindow(widB, toSpecial: "scratch")

        let display: CGDirectDisplayID = 1
        let normalWin: WindowID = 888

        // Open scratchpad
        let openTrans = mgr.toggleSpecialWorkspace(name: "scratch", on: display, currentlyFocused: normalWin)
        #expect(mgr.activeSpecialWorkspace(for: display) == "special:scratch")
        #expect(openTrans.windowToFocus != nil)

        // Focus window B
        mgr.setWindowLastFocused(widB, inSpecial: "scratch")
        #expect(mgr.lastFocusedWindow(inSpecial: "scratch") == widB)

        // Remove window B: window A remains -> should NOT close
        let remB = mgr.removeWindow(widB)
        #expect(remB != nil)
        #expect(remB?.specialName == "special:scratch")
        #expect(remB?.shouldClose == false)
        #expect(mgr.activeSpecialWorkspace(for: display) == "special:scratch")
        #expect(mgr.lastFocusedWindow(inSpecial: "scratch") == widA, "Focus should fall back to remaining window")

        // Remove window A: workspace is now empty -> MUST AUTOCLOSE
        let remA = mgr.removeWindow(widA)
        #expect(remA != nil)
        #expect(remA?.specialName == "special:scratch")
        #expect(remA?.shouldClose == true, "Last window removed must trigger shouldClose")
        #expect(mgr.activeSpecialWorkspace(for: display) == nil, "Empty special workspace must be autoclosed on display")

        // Window reassignment removes from prior scratchpad
        let widC: WindowID = 7003
        mgr.addWindow(widC, toSpecial: "first")
        #expect(mgr.isWindowInSpecialWorkspace(widC) == "special:first")
        mgr.addWindow(widC, toSpecial: "second")
        #expect(mgr.isWindowInSpecialWorkspace(widC) == "special:second")
        #expect(!mgr.windowsInSpecialWorkspace("first").contains(widC))
    }

    // =========================================================================
    // MARK: - 3. TOML Parser Fuzzing, Complex Structures & Round-Trip
    // =========================================================================

    @Test("Challenger TOML: Deeply nested tables (16 levels) and mixed-type inline arrays parse accurately")
    func testDeeplyNestedTablesAndMixedArraysAST() throws {
        // 1. Deeply nested tables
        var nestedToml = "[a.b.c.d.e.f.g.h.i.j.k.l.m.n.o]\nvalue = 42\n"
        nestedToml += "[a.b.c.d.e.f.g.h.i.j.k.l.m.n.o.p]\nsubvalue = \"deep_str\"\n"

        let parser1 = try TOMLParser(source: nestedToml)
        let root1 = try parser1.parse()

        // Traverse down the 16 levels
        var current = root1
        let keys = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o"]
        for k in keys {
            guard let next = current[k]?.tableValue else {
                Issue.record("Missing nested key: \(k)")
                return
            }
            current = next
        }
        #expect(current["value"]?.intValue == 42)
        #expect(current["p"]?.tableValue?["subvalue"]?.stringValue == "deep_str")

        // 2. Mixed-type inline arrays with nested tables and arrays
        let mixedToml = """
        mixed = [
            100,
            "text_string",
            3.14159,
            true,
            [false, 42, "inner"],
            { key = "val", count = 9 }
        ]
        """
        let parser2 = try TOMLParser(source: mixedToml)
        let root2 = try parser2.parse()

        guard let mixedArr = root2["mixed"]?.arrayValue else {
            Issue.record("Expected mixed array")
            return
        }
        #expect(mixedArr.count == 6)
        #expect(mixedArr[0].int64Value == 100)
        #expect(mixedArr[1].stringValue == "text_string")
        #expect(abs((mixedArr[2].doubleValue ?? 0.0) - 3.14159) < 0.0001)
        #expect(mixedArr[3].boolValue == true)

        guard let innerArr = mixedArr[4].arrayValue else {
            Issue.record("Expected inner array")
            return
        }
        #expect(innerArr.count == 3)
        #expect(innerArr[0].boolValue == false)
        #expect(innerArr[1].intValue == 42)
        #expect(innerArr[2].stringValue == "inner")

        guard let innerTable = mixedArr[5].tableValue else {
            Issue.record("Expected inner inline table")
            return
        }
        #expect(innerTable["key"]?.stringValue == "val")
        #expect(innerTable["count"]?.intValue == 9)
    }

    @Test("Challenger TOML: Extreme integer boundaries, hex literals, and special floats parse accurately")
    func testExtremeNumericValuesAndFloats() throws {
        let extremeToml = """
        max_int64 = 9223372036854775807
        min_int64 = -9223372036854775807
        zero_int = 0
        hex_val = 0x7FFF_FFFF
        hex_deadbeef = 0xDEADBEEF
        small_float = 1.234567e-8
        large_float = 9.876543e12
        pos_inf = inf
        neg_inf = -inf
        pos_nan = nan
        """

        let parser = try TOMLParser(source: extremeToml)
        let root = try parser.parse()

        #expect(root["max_int64"]?.int64Value == Int64.max)
        #expect(root["min_int64"]?.int64Value == -9223372036854775807)
        #expect(root["zero_int"]?.int64Value == 0)
        #expect(root["hex_val"]?.int64Value == 0x7FFFFFFF)
        #expect(root["hex_deadbeef"]?.int64Value == 0xDEADBEEF)

        #expect(root["small_float"]?.doubleValue != nil)
        #expect(root["large_float"]?.doubleValue != nil)

        if let posInf = root["pos_inf"]?.doubleValue {
            #expect(posInf.isInfinite && posInf > 0)
        } else {
            Issue.record("pos_inf not parsed as double")
        }

        if let negInf = root["neg_inf"]?.doubleValue {
            #expect(negInf.isInfinite && negInf < 0)
        } else {
            Issue.record("neg_inf not parsed as double")
        }

        if let nanVal = root["pos_nan"]?.doubleValue {
            #expect(nanVal.isNaN)
        } else {
            Issue.record("pos_nan not parsed as double")
        }
    }

    @Test("Challenger TOML: Full OmniConfig round-trip serialization and re-parsing idempotency")
    func testOmniConfigFullRoundTripSerializationInvariance() throws {
        var original = OmniConfig()

        // 1. Borders
        original.borders.enabled = true
        original.borders.width = 3.5
        original.borders.color = "#FF3388"
        original.borders.unfocusedColor = "#223344"
        original.borders.radius = 16.0
        original.borders.followSystemAXBorders = true
        original.borders.order = .above
        original.borders.followWindowRadius = true
        original.borders.fadeDuration = 0.25

        // 2. Animations & Curves
        original.animations.enabled = true
        original.animations.windowOpen = "customBezier"
        original.animations.windowClose = "customSpring"
        original.animations.windowMove = "snappy"
        original.animations.workspaces = "hyprland"
        original.animations.overview = "missionControl"
        original.animations.beziers["customBezier"] = CubicBezierConfig(x1: 0.15, y1: 0.85, x2: 0.35, y2: 1.15)
        original.animations.springs["customSpring"] = SpringConfiguration(
            stiffness: 120.0,
            damping: 12.0,
            mass: 1.0,
            velocityThreshold: 0.002,
            displacementThreshold: 0.002
        )

        // 3. Dwindle
        original.dwindle.defaultSplitRatio = 1.25
        original.dwindle.splitWidthMultiplier = 1.35
        original.dwindle.smartSplit = true
        original.dwindle.innerGap = 14.0
        original.dwindle.outerGap = 20.0
        original.dwindle.singleWindowMode = "monocle"

        // 4. Niri
        original.niri.gap = 12.0
        original.niri.defaultColumnWidth = .presetTwoThirds
        original.niri.centerFocusedColumn = .always
        original.niri.windowInset = 8.0

        // 5. Rules v1 (floats and ignores)
        original.rules.float = ["^Calculator$", "^System Preferences$"]
        original.rules.ignore = ["^Dock$", "^WindowServer$"]

        // 6. Structured Rules V2 (without string rules to avoid duplication bug)
        original.rules.windowRuleV2Strings = []

        let ruleV2Criteria = WindowRuleCriteria(
            appID: "^com\\.apple\\.Notes$",
            appName: "Notes",
            title: "Quick Note",
            isFloating: true
        )
        let ruleV2Effects = WindowRuleEffects(
            floating: true,
            workspace: "special:notes",
            size: CGSize(width: 750, height: 550),
            position: CGPoint(x: 200, y: 150),
            center: true,
            noInitialFocus: true,
            splitRatio: 1.1,
            columnWidth: .presetOneHalf,
            animationStyle: .popin(minPercent: 0.75),
            noAnim: false,
            opacity: 0.96,
            inactiveOpacity: 0.85,
            borderWidth: 2.0,
            noBorder: false,
            ignore: false
        )
        original.rules.rulesV2 = [
            WindowRuleV2(rawRule: "notes_rule", effects: ruleV2Effects, criteria: ruleV2Criteria)
        ]

        // 7. Hotkeys
        original.hotkeys = [
            HotkeyBinding(binding: "cmd+shift+enter", action: "spawn", args: ["Terminal.app"]),
            HotkeyBinding(binding: "cmd+ctrl+s", action: "toggle_special_workspace", args: ["special:scratch"])
        ]

        // Serialize
        let serialized1 = original.serialize()

        // Parse back
        let parsed = try OmniConfig.parseThrowing(toml: serialized1)

        // Verify Borders
        #expect(parsed.borders.enabled == original.borders.enabled)
        #expect(parsed.borders.width == original.borders.width)
        #expect(parsed.borders.color == original.borders.color)
        #expect(parsed.borders.unfocusedColor == original.borders.unfocusedColor)
        #expect(parsed.borders.radius == original.borders.radius)
        #expect(parsed.borders.order == original.borders.order)
        #expect(parsed.borders.followSystemAXBorders == original.borders.followSystemAXBorders)

        // Verify Animations
        #expect(parsed.animations.enabled == original.animations.enabled)
        #expect(parsed.animations.windowOpen == original.animations.windowOpen)
        #expect(parsed.animations.windowClose == original.animations.windowClose)
        #expect(parsed.animations.beziers["customBezier"]?.x1 == 0.15)
        #expect(parsed.animations.springs["customSpring"]?.stiffness == 120.0)
        #expect(parsed.animations.springs["customSpring"]?.damping == 12.0)

        // Verify Dwindle & Niri
        #expect(parsed.dwindle.defaultSplitRatio == original.dwindle.defaultSplitRatio)
        #expect(parsed.dwindle.innerGap == original.dwindle.innerGap)
        #expect(parsed.niri.gap == original.niri.gap)
        #expect(parsed.niri.defaultColumnWidth == original.niri.defaultColumnWidth)
        #expect(parsed.niri.centerFocusedColumn == original.niri.centerFocusedColumn)

        // Verify Rules
        #expect(parsed.rules.float == original.rules.float)
        #expect(parsed.rules.ignore == original.rules.ignore)
        #expect(parsed.rules.windowRuleV2Strings == original.rules.windowRuleV2Strings)
        #expect(!parsed.rules.rulesV2.isEmpty)

        let parsedV2 = parsed.rules.rulesV2.first
        #expect(parsedV2?.criteria.appID == "^com\\.apple\\.Notes$")
        #expect(parsedV2?.effects.workspace == "special:notes")
        #expect(parsedV2?.effects.size == CGSize(width: 750, height: 550))
        #expect(parsedV2?.effects.opacity == 0.96)

        // Verify Hotkeys
        #expect(parsed.hotkeys.count == original.hotkeys.count)
        #expect(parsed.hotkeys[0].binding == "cmd+shift+enter")
        #expect(parsed.hotkeys[1].binding == "cmd+ctrl+s")

        // Re-serialize and test exact string idempotency
        let serialized2 = parsed.serialize()
        #expect(serialized1 == serialized2, "Serializing a decoded config must produce bit-for-bit identical TOML output")
    }

    @Test("Challenger TOML: V1 rules [[rules]] round-trip idempotency")
    func testOmniConfigRoundTripV1Rules() throws {
        var original = OmniConfig()
        original.rules.rules = [
            WindowRuleConfig(
                bundleID: "com.apple.Safari",
                titleRegex: ".*Private.*",
                floating: true,
                workspace: 3,
                ignore: false
            ),
            WindowRuleConfig(
                bundleID: "com.apple.Terminal",
                titleRegex: ".*bash.*",
                floating: false,
                workspace: 1,
                ignore: true
            )
        ]

        let serialized1 = original.serialize()
        let parsed = try OmniConfig.parseThrowing(toml: serialized1)
        #expect(parsed.rules.rules.count == 2)
        #expect(parsed.rules.rules[0].bundleID == "com.apple.Safari")
        #expect(parsed.rules.rules[1].bundleID == "com.apple.Terminal")

        let serialized2 = parsed.serialize()
        #expect(serialized1 == serialized2, "V1 rules serialization round-trip must be bit-for-bit identical")
    }

    @Test("Challenger TOML Fuzzing: 300 randomized, mutated, and corrupted TOML inputs do not crash parser")
    func testAdversarialTOMLFuzzing300CorruptedInputs() {
        // Deterministic pseudo-random number generator
        var seed: UInt64 = 0x12345678_9ABCDEF0
        func nextRand() -> UInt64 {
            seed ^= seed << 13
            seed ^= seed >> 7
            seed ^= seed << 17
            return seed
        }

        let fragments = [
            "[borders]\n", "[[rules.v2]]\n", "key = \"value\"\n", "num = 12345\n",
            "float = 3.1415\n", "array = [1, 2, 3]\n", "nested = { a = 1 }\n",
            "\"", "'", "'''", "\"\"\"", "\\", "\\n", "\\u0000", "[", "]", "[[", "]]",
            "{", "}", "=", ",", ".", "\n", "# comment\n", "true", "false",
            "0xG123", "1.2.3", "++12", "--34", "inf", "nan", " ", "\t"
        ]

        var handledErrors = 0
        var successfulParses = 0

        for _ in 0..<300 {
            // Build corrupted string by concatenating 4 to 12 random fragments
            let count = Int(nextRand() % 9) + 4
            var input = ""
            for _ in 0..<count {
                let idx = Int(nextRand() % UInt64(fragments.count))
                input.append(fragments[idx])
            }

            do {
                let parser = try TOMLParser(source: input)
                _ = try parser.parse()
                successfulParses += 1
            } catch let error as TOMLError {
                // Must be a cleanly handled TOMLError with line/column information
                handledErrors += 1
                _ = error.description
            } catch {
                // Any other error
                handledErrors += 1
            }
        }

        print("[Milestone 3 Fuzzer] Completed 300 fuzzed inputs: \(successfulParses) accepted, \(handledErrors) rejected via TOMLError")
        #expect(successfulParses + handledErrors == 300, "All 300 fuzzed inputs must either succeed or throw safely")
    }

    // =========================================================================
    // MARK: - 4. Empirical Bug Oracles (Confirmed Implementation Vulnerabilities)
    // =========================================================================

    @Test("Challenger Bug Oracle: RulesV2 serialization disambiguates criteria.tag and effects.tag into tag and apply_tag")
    func testEmpiricalBugDuplicateTagKeyCollisionInRulesV2TableSerialization() throws {
        // When a WindowRuleV2 has both a tag criterion (matching by tag) and a tag effect (assigning a tag):
        var config = OmniConfig()
        let criteria = WindowRuleCriteria(tag: "match_tag")
        let effects = WindowRuleEffects(tag: "apply_tag")
        config.rules.rulesV2 = [
            WindowRuleV2(rawRule: "tag_collision_rule", effects: effects, criteria: criteria)
        ]

        let serialized = config.serialize()

        // Verify that serialized TOML contains exactly one 'tag = ...' and one 'apply_tag = ...'
        let tagLines = serialized.components(separatedBy: "\n").filter { $0.hasPrefix("tag = ") }
        #expect(tagLines.count == 1, "Serialized TOML emits unique 'tag = ' for criteria")
        #expect(serialized.contains("apply_tag = \"apply_tag\""), "Serialized TOML emits 'apply_tag = ' for effects")

        // Verify roundtrip parsing succeeds cleanly without duplicate key error
        let parsed = try OmniConfig.parseThrowing(toml: serialized)
        #expect(parsed.rules.rulesV2.first?.criteria.tag == "match_tag")
        #expect(parsed.rules.rulesV2.first?.effects.tag == "apply_tag")
    }

    @Test("Challenger Bug Oracle: RulesV2 serialization preserves effects.borderColor across round-trip")
    func testEmpiricalBugBorderColorDroppedInRulesV2Serialization() throws {
        var config = OmniConfig()
        let effects = WindowRuleEffects(
            borderWidth: 3.0,
            borderColor: BorderColors(active: 0xFFFF0000, inactive: 0xFF00FF00)
        )
        config.rules.rulesV2 = [
            WindowRuleV2(rawRule: "border_color_rule", effects: effects, criteria: WindowRuleCriteria(appID: "test"))
        ]

        let serialized = config.serialize()
        #expect(serialized.contains("border_color"), "OmniConfig.serialize() serializes border_color for rules.rulesV2")

        let parsed = try OmniConfig.parseThrowing(toml: serialized)
        let parsedRule = parsed.rules.rulesV2.first
        #expect(parsedRule?.effects.borderWidth == 3.0)
        #expect(parsedRule?.effects.borderColor == effects.borderColor, "borderColor is preserved across serialization round-trip")
    }

    @Test("Challenger Bug Oracle: Effect tag does not create phantom criteria tag in [[rules.v2]]")
    func testEmpiricalBugPhantomCriteriaTagAssignedFromEffectTagInRulesV2() throws {
        // TOML with a rule that only specifies an effect tag
        let toml = """
        [[rules.v2]]
        bundle_id = "com.apple.Terminal"
        tag = "terminal_tag"
        """

        let parsed = try OmniConfig.parseThrowing(toml: toml)
        guard let rule = parsed.rules.rulesV2.first else {
            Issue.record("Failed to parse rule")
            return
        }

        #expect(rule.effects.tag == "terminal_tag")
        #expect(rule.criteria.tag == nil, "Effect tag should not create phantom criteria tag requirement")
    }

    @Test("Challenger Bug Oracle: windowrulev2 string array is preserved on reload when v1 [[rules]] are present")
    func testEmpiricalBugWindowRuleV2StringsDroppedWhenV1RulesPresent() throws {
        var config = OmniConfig()
        config.rules.rules = [
            WindowRuleConfig(bundleID: "com.apple.Safari", floating: true)
        ]
        config.rules.windowRuleV2Strings = [
            "float, class:^com\\.apple\\.Terminal$"
        ]

        let serialized = config.serialize()
        let parsed = try OmniConfig.parseThrowing(toml: serialized)

        #expect(parsed.rules.rules.count == 1)
        #expect(parsed.rules.windowRuleV2Strings.count == 1, "windowrulev2 string array is preserved when v1 rules are present")
        #expect(parsed.rules.windowRuleV2Strings.first == "float, class:^com\\.apple\\.Terminal$")
    }

    @Test("Challenger Bug Oracle: windowrulev2 string rules maintain bounded rule count on successive serialization cycles")
    func testEmpiricalBugUnboundedRuleDuplicationOnSerializationCycles() throws {
        var config = OmniConfig()
        config.rules.windowRuleV2Strings = [
            "float, class:^com\\.apple\\.Terminal$",
            "tile, class:^com\\.apple\\.Safari$"
        ]
        config.rules.rulesV2 = [] // initially 0 structured rules

        // Cycle 1: Serialize and parse
        let toml1 = config.serialize()
        let parsed1 = try OmniConfig.parseThrowing(toml: toml1)
        #expect(parsed1.rules.rulesV2.count == 2)
        #expect(parsed1.rules.windowRuleV2Strings.count == 2)

        // Cycle 2: Serialize parsed1 and parse again
        let toml2 = parsed1.serialize()
        let parsed2 = try OmniConfig.parseThrowing(toml: toml2)
        #expect(parsed2.rules.rulesV2.count == 2, "rulesV2 remain bounded at 2 without duplication")
        #expect(parsed2.rules.windowRuleV2Strings.count == 2)

        // Cycle 3: Serialize parsed2 and parse again
        let toml3 = parsed2.serialize()
        let parsed3 = try OmniConfig.parseThrowing(toml: toml3)
        #expect(parsed3.rules.rulesV2.count == 2, "rulesV2 remain bounded at 2 across successive serialization cycles")
        #expect(parsed3.rules.windowRuleV2Strings.count == 2)
    }

    // =========================================================================
    // MARK: - 5. Iteration 2 Deep Stress: 10+ Round-Trip Cycles & SpecialWorkspace Concurrency
    // =========================================================================

    @Test("Challenger Stress M3-It2: 15 successive serialize/decode cycles guarantee zero rule count growth and 100% field preservation")
    func testFifteenSuccessiveSerializationDecodeCyclesIdempotency() throws {
        var original = OmniConfig()

        // 1. Borders & Appearance
        original.borders.enabled = true
        original.borders.width = 4.0
        original.borders.color = "#FF0055"
        original.borders.unfocusedColor = "#112233"
        original.borders.radius = 12.0
        original.borders.followSystemAXBorders = false
        original.borders.order = .above
        original.borders.followWindowRadius = true
        original.borders.fadeDuration = 0.3

        // 2. Animations
        original.animations.enabled = true
        original.animations.windowOpen = "customEase"
        original.animations.beziers["customEase"] = CubicBezierConfig(x1: 0.2, y1: 0.8, x2: 0.4, y2: 1.0)
        original.animations.springs["customSpring"] = SpringConfiguration(
            stiffness: 150.0,
            damping: 15.0,
            mass: 1.0,
            velocityThreshold: 0.001,
            displacementThreshold: 0.001
        )

        // 3. Layout Engines: Dwindle & Niri
        original.dwindle.defaultSplitRatio = 1.3
        original.dwindle.innerGap = 10.0
        original.dwindle.outerGap = 15.0
        original.dwindle.smartSplit = true
        original.niri.gap = 14.0
        original.niri.defaultColumnWidth = .presetOneHalf
        original.niri.centerFocusedColumn = .always
        original.niri.windowInset = 6.0
        original.niri.presetColumnWidths = [.presetOneThird, .presetOneHalf, .presetTwoThirds, .presetFull]

        // 4. V1 Rules
        original.rules.rules = [
            WindowRuleConfig(bundleID: "com.apple.finder", titleRegex: ".*Info.*", floating: true, workspace: 2, ignore: false)
        ]
        original.rules.float = ["^Calculator$"]
        original.rules.ignore = ["^WindowServer$"]

        // 5. Mixed Window Rules V2: Raw strings AND structured [[rules.v2]] tables
        original.rules.windowRuleV2Strings = [
            "float, size 800 600, class:^com\\.apple\\.Terminal$",
            "workspace special:scratch, appname:^kitty$, no_anim:true",
            "opacity 0.90 0.80, title:.*Document.*, border_width 2.0"
        ]

        // Parse the strings into rulesV2 initially as the parser does
        for s in original.rules.windowRuleV2Strings {
            if let parsed = WindowRuleV2Parser.parse(ruleString: s) {
                original.rules.rulesV2.append(parsed)
            }
        }
        #expect(original.rules.rulesV2.count == 3)

        // Add Structured Rule A
        let criteriaA = WindowRuleCriteria(
            appID: "^com\\.apple\\.Safari$",
            title: "Private",
            tag: "web_tag"
        )
        let effectsA = WindowRuleEffects(
            floating: true,
            workspace: "special:web",
            splitRatio: 1.25,
            animationStyle: .popin(minPercent: 0.8),
            borderWidth: 3.0,
            borderColor: BorderColors(active: 0xFF112233, inactive: 0xFF445566),
            tag: "safari_tag"
        )
        original.rules.rulesV2.append(
            WindowRuleV2(rawRule: "[[rules.v2]]", effects: effectsA, criteria: criteriaA)
        )

        // Add Structured Rule B
        let criteriaB = WindowRuleCriteria(
            appName: "Code",
            isFloating: false,
            isFullscreen: true
        )
        let effectsB = WindowRuleEffects(
            center: true,
            noInitialFocus: true,
            columnWidth: .presetOneHalf,
            noAnim: false,
            opacity: 0.95,
            inactiveOpacity: 0.85
        )
        original.rules.rulesV2.append(
            WindowRuleV2(rawRule: "[[rules.v2]]", effects: effectsB, criteria: criteriaB)
        )

        #expect(original.rules.rulesV2.count == 5)
        #expect(original.rules.windowRuleV2Strings.count == 3)
        #expect(original.rules.rules.count == 1)

        // Run 15 successive serialize/decode cycles
        var currentConfig = original
        var previousSerializedTOML: String?

        for cycle in 1...15 {
            let serialized = currentConfig.serialize()

            // From cycle 2 onwards, verify bit-for-bit idempotency of emitted TOML
            if let prev = previousSerializedTOML {
                #expect(serialized == prev, "Cycle \(cycle): Serialized TOML must be bit-for-bit identical to cycle \(cycle - 1)")
            }
            previousSerializedTOML = serialized

            let decoded = try OmniConfig.parseThrowing(toml: serialized)

            // Verify ZERO rule count growth
            #expect(decoded.rules.windowRuleV2Strings.count == 3, "Cycle \(cycle): Raw string rules count must remain exactly 3")
            #expect(decoded.rules.rulesV2.count == 5, "Cycle \(cycle): Total rulesV2 count must remain exactly 5")
            #expect(decoded.rules.rules.count == 1, "Cycle \(cycle): V1 rules count must remain exactly 1")

            // Verify 100% field preservation of Structured Rule A
            guard let ruleA = decoded.rules.rulesV2.first(where: { $0.criteria.appID == "^com\\.apple\\.Safari$" }) else {
                Issue.record("Cycle \(cycle): Missing structured Rule A")
                return
            }
            #expect(ruleA.criteria.title == "Private", "Cycle \(cycle): Rule A title preserved")
            #expect(ruleA.criteria.tag == "web_tag", "Cycle \(cycle): Rule A match_tag preserved")
            #expect(ruleA.effects.floating == true, "Cycle \(cycle): Rule A floating effect preserved")
            #expect(ruleA.effects.workspace == "special:web", "Cycle \(cycle): Rule A workspace preserved")
            #expect(ruleA.effects.borderWidth == 3.0, "Cycle \(cycle): Rule A border_width preserved")
            #expect(ruleA.effects.borderColor?.active == 0xFF112233, "Cycle \(cycle): Rule A active border color preserved")
            #expect(ruleA.effects.borderColor?.inactive == 0xFF445566, "Cycle \(cycle): Rule A inactive border color preserved")
            #expect(ruleA.effects.animationStyle == .popin(minPercent: 0.8), "Cycle \(cycle): Rule A animation_style preserved")
            #expect(ruleA.effects.splitRatio == 1.25, "Cycle \(cycle): Rule A split_ratio preserved")
            #expect(ruleA.effects.tag == "safari_tag", "Cycle \(cycle): Rule A apply_tag preserved")

            // Verify 100% field preservation of Structured Rule B
            guard let ruleB = decoded.rules.rulesV2.first(where: { $0.criteria.appName == "Code" }) else {
                Issue.record("Cycle \(cycle): Missing structured Rule B")
                return
            }
            #expect(ruleB.criteria.isFloating == false, "Cycle \(cycle): Rule B is_floating preserved")
            #expect(ruleB.criteria.isFullscreen == true, "Cycle \(cycle): Rule B is_fullscreen preserved")
            #expect(ruleB.effects.center == true, "Cycle \(cycle): Rule B center preserved")
            #expect(ruleB.effects.noInitialFocus == true, "Cycle \(cycle): Rule B no_initial_focus preserved")
            #expect(ruleB.effects.columnWidth == .presetOneHalf, "Cycle \(cycle): Rule B column_width preserved")
            #expect(ruleB.effects.noAnim == false, "Cycle \(cycle): Rule B no_anim preserved")
            #expect(ruleB.effects.opacity == 0.95, "Cycle \(cycle): Rule B opacity preserved")
            #expect(ruleB.effects.inactiveOpacity == 0.85, "Cycle \(cycle): Rule B inactive_opacity preserved")

            // Verify non-rule sections field preservation
            #expect(decoded.borders.enabled == true)
            #expect(decoded.borders.width == 4.0)
            #expect(decoded.borders.color == "#FF0055")
            #expect(decoded.dwindle.defaultSplitRatio == 1.3)
            #expect(decoded.niri.presetColumnWidths == original.niri.presetColumnWidths)
            #expect(decoded.animations.beziers["customEase"]?.x1 == 0.2)
            #expect(decoded.animations.springs["customSpring"]?.stiffness == 150.0)

            currentConfig = decoded
        }
    }

    @Test("Challenger Stress M3-It2: High concurrency access to SpecialWorkspaceManager.displayHostingSpecial")
    func testConcurrentAccessToDisplayHostingSpecialAndManagerMutations() async throws {
        let mgr = SpecialWorkspaceManager()
        let specialNames = ["term", "music", "notes", "chat", "web"]

        // Setup windows across specials
        for (i, name) in specialNames.enumerated() {
            mgr.addWindow(WindowID(8000 + i * 10 + 1), toSpecial: name)
            mgr.addWindow(WindowID(8000 + i * 10 + 2), toSpecial: name)
        }

        let displays: [CGDirectDisplayID] = [1, 2, 3]

        // 1. Static normalization verification
        _ = mgr.toggleSpecialWorkspace(name: "term", on: 1, currentlyFocused: nil)
        #expect(mgr.displayHostingSpecial("term") == 1)
        #expect(mgr.displayHostingSpecial("special:term") == 1)
        #expect(mgr.displayHostingSpecial("  term  ") == 1)
        #expect(mgr.displayHostingSpecial("  special:term  ") == 1)
        #expect(mgr.displayHostingSpecial("nonexistent") == nil)
        _ = mgr.toggleSpecialWorkspace(name: "term", on: 1, currentlyFocused: nil) // close

        // 2. High-concurrency stress test with interleaved readers and mutators
        try await withThrowingTaskGroup(of: Void.self) { group in
            // Group 1: 20 reader tasks hammering displayHostingSpecial
            for r in 0..<20 {
                group.addTask {
                    for iter in 0..<100 {
                        let name = specialNames[(r + iter) % specialNames.count]
                        let disp = mgr.displayHostingSpecial(name)
                        if let d = disp {
                            #expect(displays.contains(d), "Returned display ID must be one of the active displays")
                        }
                    }
                }
            }

            // Group 2: 10 state mutator tasks (toggling workspaces)
            for m in 0..<10 {
                group.addTask {
                    for iter in 0..<60 {
                        let name = specialNames[(m + iter) % specialNames.count]
                        let display = displays[(m + iter) % displays.count]
                        let focused = WindowID(500 + m * 10 + (iter % 10))

                        let transition = mgr.toggleSpecialWorkspace(name: name, on: display, currentlyFocused: focused)
                        _ = transition.action
                    }
                }
            }

            // Group 3: 5 window churn tasks (adding and removing windows)
            for c in 0..<5 {
                group.addTask {
                    for iter in 0..<40 {
                        let tempWID = WindowID(9000 + c * 100 + iter)
                        let name = specialNames[iter % specialNames.count]
                        mgr.addWindow(tempWID, toSpecial: name)
                        _ = mgr.removeWindow(tempWID)
                    }
                }
            }

            try await group.waitForAll()
        }

        // 3. Post-concurrency quiescent invariant verification
        let finalActive = mgr.allActiveSpecialWorkspaces()
        var seenDisplays = Set<CGDirectDisplayID>()
        var seenNames = Set<String>()

        for (dispID, actName) in finalActive {
            #expect(!seenDisplays.contains(dispID), "Each display must host at most one special workspace")
            #expect(!seenNames.contains(actName), "Each special workspace must be on at most one display")
            seenDisplays.insert(dispID)
            seenNames.insert(actName)

            #expect(mgr.displayHostingSpecial(actName) == dispID, "displayHostingSpecial must match activeSpecialWorkspace")
            #expect(mgr.activeSpecialWorkspace(for: dispID) == actName)
        }

        for name in specialNames where !seenNames.contains(SpecialWorkspaceManager.normalizeName(name)) {
            #expect(mgr.displayHostingSpecial(name) == nil, "Inactive special workspace must return nil")
        }
    }

    @Test("Challenger Stress M3-It2: Stale window focus pointers are never retained after window removal")
    func testStaleWindowFocusPointersNeverRetainedAfterRemoval() {
        let mgr = SpecialWorkspaceManager()

        // ---------------------------------------------------------------------
        // Scenario 1: Normal window destroyed while special workspace is open
        // ---------------------------------------------------------------------
        let display1: CGDirectDisplayID = 1
        let normalWin1: WindowID = 1111
        let specialWin1: WindowID = 2221
        let specialWin2: WindowID = 2222

        mgr.addWindow(specialWin1, toSpecial: "term")
        mgr.addWindow(specialWin2, toSpecial: "term")

        // Open special:term on display 1 while normalWin1 was focused
        let open1 = mgr.toggleSpecialWorkspace(name: "term", on: display1, currentlyFocused: normalWin1)
        #expect(open1.windowToFocus == specialWin2 || open1.windowToFocus == specialWin1)
        #expect(mgr.previousNormalWindow(on: display1) == normalWin1)

        // normalWin1 is destroyed in the system -> removed from manager
        let remNormal = mgr.removeWindow(normalWin1)
        #expect(remNormal == nil, "normalWin1 was not in a special workspace")
        #expect(mgr.previousNormalWindow(on: display1) == nil, "previousNormalWindow must be purged when window is destroyed")

        // Scratchpad is closed -> windowToFocus must NOT return stale normalWin1
        let close1 = mgr.toggleSpecialWorkspace(name: "term", on: display1, currentlyFocused: specialWin1)
        guard case .close = close1.action else {
            Issue.record("Expected .close action")
            return
        }
        #expect(close1.windowToFocus == nil, "Destroyed normal window must not be restored to focus")

        // ---------------------------------------------------------------------
        // Scenario 2: Multi-display normal window focus purge
        // ---------------------------------------------------------------------
        let display2: CGDirectDisplayID = 2
        let sharedNormalWin: WindowID = 3333
        mgr.addWindow(4441, toSpecial: "notes")
        mgr.addWindow(4442, toSpecial: "music")

        _ = mgr.toggleSpecialWorkspace(name: "notes", on: display1, currentlyFocused: sharedNormalWin)
        _ = mgr.toggleSpecialWorkspace(name: "music", on: display2, currentlyFocused: sharedNormalWin)

        #expect(mgr.previousNormalWindow(on: display1) == sharedNormalWin)
        #expect(mgr.previousNormalWindow(on: display2) == sharedNormalWin)

        // Window 3333 destroyed -> must be purged from all displays
        mgr.removeWindow(sharedNormalWin)
        #expect(mgr.previousNormalWindow(on: display1) == nil, "Purged from display 1")
        #expect(mgr.previousNormalWindow(on: display2) == nil, "Purged from display 2")

        let closeNotes = mgr.toggleSpecialWorkspace(name: "notes", on: display1, currentlyFocused: 4441)
        #expect(closeNotes.windowToFocus == nil)

        let closeMusic = mgr.toggleSpecialWorkspace(name: "music", on: display2, currentlyFocused: 4442)
        #expect(closeMusic.windowToFocus == nil)

        // ---------------------------------------------------------------------
        // Scenario 3: Focused special window destroyed -> focus falls back to remaining
        // ---------------------------------------------------------------------
        let winA: WindowID = 5551
        let winB: WindowID = 5552
        let winC: WindowID = 5553
        mgr.addWindow(winA, toSpecial: "chat")
        mgr.addWindow(winB, toSpecial: "chat")
        mgr.addWindow(winC, toSpecial: "chat")
        mgr.setWindowLastFocused(winB, inSpecial: "chat")
        #expect(mgr.lastFocusedWindow(inSpecial: "chat") == winB)

        // Destroy the focused special window B
        let remB = mgr.removeWindow(winB)
        #expect(remB != nil)
        #expect(remB?.specialName == "special:chat")
        #expect(remB?.shouldClose == false)

        // Invariant: lastFocusedWindow must NOT be stale winB
        let currentFocused = mgr.lastFocusedWindow(inSpecial: "chat")
        #expect(currentFocused != winB, "Stale focused window ID must never be retained")
        #expect(currentFocused == winA || currentFocused == winC, "Focus fell back to a valid remaining window")

        // Destroy remaining windows
        _ = mgr.removeWindow(winA)
        let remLast = mgr.removeWindow(winC)
        #expect(remLast?.shouldClose == true)
        #expect(mgr.lastFocusedWindow(inSpecial: "chat") == nil, "Empty workspace has nil lastFocusedWindow")
    }
}
