import Foundation
import CoreGraphics

// =============================================================================
// MARK: - WindowRuleV2Parser
// =============================================================================

/// Parser for Hyprland-style `windowrulev2` declarations.
public enum WindowRuleV2Parser {

    /// Parses a raw rule string into a strongly-typed `WindowRuleV2`.
    /// Format: `[windowrulev2 = ] EFFECT [ARGS], CRITERION:VAL, CRITERION:VAL, ...`
    public static func parse(ruleString: String) -> WindowRuleV2? {
        var line = ruleString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        // Strip optional prefix "windowrulev2 =" or "windowrulev2="
        if line.lowercased().hasPrefix("windowrulev2") {
            if let eqIdx = line.firstIndex(of: "=") {
                line = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let tokens = splitByCommaRespectingQuotes(line)
        guard !tokens.isEmpty else { return nil }

        var effects = WindowRuleEffects()
        var criteria = WindowRuleCriteria()

        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if let (critKey, critVal) = extractCriterion(trimmed) {
                applyCriterion(key: critKey, value: critVal, to: &criteria)
            } else {
                applyEffect(token: trimmed, to: &effects)
            }
        }

        return WindowRuleV2(rawRule: ruleString, effects: effects, criteria: criteria)
    }

    // MARK: - Parsing Helpers

    private static func splitByCommaRespectingQuotes(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        var quoteChar: Character = "\""

        for char in text {
            if (char == "\"" || char == "'") {
                if inQuotes && char == quoteChar {
                    inQuotes = false
                } else if !inQuotes {
                    inQuotes = true
                    quoteChar = char
                }
                current.append(char)
            } else if char == "," && !inQuotes {
                tokens.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private static let criteriaPrefixes: [String] = [
        "class:", "app_id:", "appid:", "bundle_id:", "bundleid:",
        "appname:", "app_name:",
        "title:",
        "initialtitle:", "initial_title:",
        "floating:", "isfloating:", "float:",
        "fullscreen:", "isfullscreen:",
        "onworkspace:", "workspace:",
        "tag:"
    ]

    private static func extractCriterion(_ token: String) -> (String, String)? {
        let lower = token.lowercased()

        // Distinguish effect "workspace <name>" from criterion "workspace:<name>"
        if lower.hasPrefix("workspace ") {
            return nil
        }

        for prefix in criteriaPrefixes {
            if lower.hasPrefix(prefix) {
                let key = String(prefix.dropLast())
                let value = String(token.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                // Strip surrounding quotes if present
                let cleanVal: String
                if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
                    cleanVal = String(value.dropFirst().dropLast())
                } else {
                    cleanVal = value
                }
                return (key, cleanVal)
            }
        }

        return nil
    }

    private static func applyCriterion(key: String, value: String, to criteria: inout WindowRuleCriteria) {
        let k = key.lowercased()
        switch k {
        case "class", "app_id", "appid", "bundle_id", "bundleid":
            criteria.appID = value
        case "appname", "app_name":
            criteria.appName = value
        case "title":
            criteria.title = value
        case "initialtitle", "initial_title":
            criteria.initialTitle = value
        case "floating", "isfloating", "float":
            let v = value.lowercased()
            criteria.isFloating = (v == "1" || v == "true" || v == "yes")
        case "fullscreen", "isfullscreen":
            let v = value.lowercased()
            criteria.isFullscreen = (v == "1" || v == "true" || v == "yes")
        case "onworkspace", "workspace":
            criteria.workspace = value
        case "tag":
            criteria.tag = value
        default:
            break
        }
    }

    private static func applyEffect(token: String, to effects: inout WindowRuleEffects) {
        let parts = token.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = parts.first else { return }
        let command = first.lowercased()
        let args = parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        switch command {
        case "float", "floating":
            effects.floating = true
        case "tile", "tiled":
            effects.floating = false
        case "workspace":
            if !args.isEmpty {
                effects.workspace = args
            }
        case "size":
            effects.size = parseSize(args)
        case "move", "position":
            effects.position = parsePosition(args)
        case "center":
            effects.center = true
        case "noinitialfocus", "no_initial_focus":
            effects.noInitialFocus = true
        case "splitratio", "split_ratio":
            if let r = Double(args) {
                effects.splitRatio = max(0.1, min(1.9, r))
            }
        case "columnwidth", "column_width":
            effects.columnWidth = parseColumnWidth(args)
        case "animation":
            effects.animationStyle = AnimationStyle.parse(string: args)
        case "noanim", "no_anim":
            effects.noAnim = true
        case "opacity":
            parseOpacity(args, to: &effects)
        case "bordersize", "border_size", "borderwidth", "border_width":
            if let w = Double(args) {
                effects.borderWidth = max(0.0, CGFloat(w))
            }
        case "bordercolor", "border_color":
            effects.borderColor = BorderColors(hex: args)
        case "noborder", "no_border":
            effects.noBorder = true
        case "tag":
            if !args.isEmpty {
                effects.tag = args
            }
        case "ignore":
            effects.ignore = true
        default:
            break
        }
    }

    private static func parseSize(_ string: String) -> CGSize? {
        let parts = string.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        guard parts.count >= 2 else { return nil }

        func parseDim(_ s: String) -> CGFloat? {
            let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.hasSuffix("%"), let val = Double(clean.dropLast()) {
                return CGFloat(val) // percentage value preserved
            }
            if let val = Double(clean) {
                return CGFloat(val)
            }
            return nil
        }

        guard let w = parseDim(parts[0]), let h = parseDim(parts[1]) else { return nil }
        return CGSize(width: max(5.0, w), height: max(5.0, h))
    }

    private static func parsePosition(_ string: String) -> CGPoint? {
        let parts = string.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        guard parts.count >= 2 else { return nil }
        guard let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return CGPoint(x: CGFloat(x), y: CGFloat(y))
    }

    private static func parseColumnWidth(_ string: String) -> ColumnWidth? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "1/3": return .presetOneThird
        case "1/2": return .presetOneHalf
        case "2/3": return .presetTwoThirds
        case "1/1", "1", "full": return .presetFull
        default:
            if let val = Double(trimmed) {
                if val <= 1.0 {
                    return .proportion(CGFloat(val))
                } else {
                    return .fixed(CGFloat(val))
                }
            }
            return nil
        }
    }

    private static func parseOpacity(_ string: String, to effects: inout WindowRuleEffects) {
        let parts = string.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if let first = parts.first, let active = Float(first) {
            effects.opacity = max(0.0, min(1.0, active))
        }
        if parts.count > 1, let inactive = Float(parts[1]) {
            effects.inactiveOpacity = max(0.0, min(1.0, inactive))
        }
    }
}

// =============================================================================
// MARK: - WindowRuleV2Engine
// =============================================================================

/// Thread-safe rules engine matching window criteria against cached regular expressions
/// and aggregating static/dynamic effect overrides.
public final class WindowRuleV2Engine: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: [WindowRuleV2] = []
    private var regexCache: [String: NSRegularExpression] = [:]

    public init(rules: [WindowRuleV2] = []) {
        self.rules = rules
    }

    // MARK: - Rule Management

    public func addRule(_ rule: WindowRuleV2) {
        lock.lock()
        defer { lock.unlock() }
        rules.append(rule)
    }

    public func addRules(_ newRules: [WindowRuleV2]) {
        lock.lock()
        defer { lock.unlock() }
        rules.append(contentsOf: newRules)
    }

    public func setRules(_ newRules: [WindowRuleV2]) {
        lock.lock()
        defer { lock.unlock() }
        rules = newRules
    }

    public func allRules() -> [WindowRuleV2] {
        lock.lock()
        defer { lock.unlock() }
        return rules
    }

    public func removeRule(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        rules.removeAll(where: { $0.id == id })
    }

    public func removeAllRules() {
        lock.lock()
        defer { lock.unlock() }
        rules.removeAll()
        regexCache.removeAll()
    }

    @discardableResult
    public func parseAndAddRule(string: String) -> WindowRuleV2? {
        guard let rule = WindowRuleV2Parser.parse(ruleString: string) else {
            return nil
        }
        addRule(rule)
        return rule
    }

    // MARK: - Rule Evaluation

    /// Evaluates all configured rules against window metadata and returns aggregated effects.
    /// Rules are evaluated sequentially; later matching rules override earlier ones for non-nil properties.
    public func evaluate(
        appID: String? = nil,
        appName: String? = nil,
        title: String? = nil,
        initialTitle: String? = nil,
        isFloating: Bool = false,
        isFullscreen: Bool = false,
        workspace: String? = nil,
        tag: String? = nil
    ) -> WindowRuleEffects {
        lock.lock()
        defer { lock.unlock() }

        var combined = WindowRuleEffects()

        for rule in rules {
            if matches(
                criteria: rule.criteria,
                appID: appID,
                appName: appName,
                title: title,
                initialTitle: initialTitle,
                isFloating: isFloating,
                isFullscreen: isFullscreen,
                workspace: workspace,
                tag: tag
            ) {
                combined.merge(with: rule.effects)
            }
        }

        return combined
    }

    // MARK: - Matching Logic

    private func matches(
        criteria: WindowRuleCriteria,
        appID: String?,
        appName: String?,
        title: String?,
        initialTitle: String?,
        isFloating: Bool,
        isFullscreen: Bool,
        workspace: String?,
        tag: String?
    ) -> Bool {
        // If criteria is empty, rule matches unconditionally
        if criteria.isEmpty {
            return true
        }

        // 1. appID / bundle ID regex match
        if let pattern = criteria.appID {
            guard let target = appID, regexMatches(pattern: pattern, target: target, caseInsensitive: false) else {
                return false
            }
        }

        // 2. appName regex match (case-insensitive)
        if let pattern = criteria.appName {
            guard let target = appName, regexMatches(pattern: pattern, target: target, caseInsensitive: true) else {
                return false
            }
        }

        // 3. title regex match
        if let pattern = criteria.title {
            guard let target = title, regexMatches(pattern: pattern, target: target, caseInsensitive: false) else {
                return false
            }
        }

        // 4. initialTitle regex match
        if let pattern = criteria.initialTitle {
            guard let target = initialTitle, regexMatches(pattern: pattern, target: target, caseInsensitive: false) else {
                return false
            }
        }

        // 5. isFloating exact match
        if let expectedFloating = criteria.isFloating {
            if expectedFloating != isFloating {
                return false
            }
        }

        // 6. isFullscreen exact match
        if let expectedFullscreen = criteria.isFullscreen {
            if expectedFullscreen != isFullscreen {
                return false
            }
        }

        // 7. workspace match (exact or regex)
        if let expectedWS = criteria.workspace {
            guard let currentWS = workspace else { return false }
            if expectedWS != currentWS && !regexMatches(pattern: expectedWS, target: currentWS, caseInsensitive: true) {
                return false
            }
        }

        // 8. tag match
        if let expectedTag = criteria.tag {
            guard let currentTag = tag, expectedTag == currentTag else {
                return false
            }
        }

        return true
    }

    private func regexMatches(pattern: String, target: String, caseInsensitive: Bool) -> Bool {
        let cacheKey = "\(caseInsensitive ? "i:" : "c:")\(pattern)"
        let regex: NSRegularExpression

        if let cached = regexCache[cacheKey] {
            regex = cached
        } else {
            var options: NSRegularExpression.Options = []
            if caseInsensitive {
                options.insert(.caseInsensitive)
            }
            guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else {
                // Invalid regex: fall back to literal substring/exact match
                if caseInsensitive {
                    return target.lowercased().contains(pattern.lowercased())
                } else {
                    return target.contains(pattern)
                }
            }
            regexCache[cacheKey] = compiled
            regex = compiled
        }

        let targetNSString = target as NSString
        let matchRange = regex.rangeOfFirstMatch(
            in: target,
            options: [],
            range: NSRange(location: 0, length: targetNSString.length)
        )
        return matchRange.location != NSNotFound
    }
}
