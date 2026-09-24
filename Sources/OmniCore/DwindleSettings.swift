import Foundation
import CoreGraphics

// MARK: - GapInsets

/// Insets defining display edge padding (outer gaps).
public struct GapInsets: Sendable, Equatable, Codable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public init(all: CGFloat) {
        self.top = all
        self.left = all
        self.bottom = all
        self.right = all
    }

    public static let zero = GapInsets(all: 0)
}

// MARK: - SingleWindowMode

/// Layout mode when only a single window occupies a workspace.
public enum SingleWindowMode: String, Sendable, Hashable, Equatable, Codable, CaseIterable {
    /// Window covers the entire tiling area without outer gaps.
    case fullscreen
    /// Window respects outer gaps like normal tiled windows.
    case tiled
    /// Window maintains an aspect-fit rectangle centered in the tiling area.
    case fit
}

// MARK: - DwindleSettings

/// Configuration knobs controlling BSP / Dwindle splitting, spacing, and border clearance.
public struct DwindleSettings: Sendable, Equatable, Codable {
    /// Default ratio for new splits (1.0 = equal 50/50 split).
    public var defaultSplitRatio: CGFloat
    /// Aspect ratio multiplier when deciding split orientation (width >= height * multiplier -> horizontal).
    public var splitWidthMultiplier: CGFloat
    /// Automatically select split orientation based on node aspect ratio.
    public var smartSplit: Bool
    /// Distance in points between adjacent tiled windows.
    public var innerGap: CGFloat
    /// Outer edge padding between tiled windows and display edges.
    public var outerGaps: GapInsets
    /// Behavior when only a single window is tiled on the display.
    public var singleWindowMode: SingleWindowMode
    /// Minimum allowed dimensions for a leaf tile.
    public var minWindowSize: CGSize
    /// Extra clearance inset in points reserved around window leaf rects for borders.
    /// Typically set to BorderGeometry.clearance(width:scale:).
    public var windowInset: CGFloat

    /// Convenience accessor for uniform outer gap.
    public var outerGap: CGFloat {
        get { outerGaps.top }
        set { outerGaps = GapInsets(all: newValue) }
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGap: CGFloat = 8.0,
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50),
        windowInset: CGFloat = 0.0
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = GapInsets(all: outerGap)
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
        self.windowInset = windowInset
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGaps: GapInsets,
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50),
        windowInset: CGFloat = 0.0
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = outerGaps
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
        self.windowInset = windowInset
    }

    private enum CodingKeys: String, CodingKey {
        case defaultSplitRatio, splitWidthMultiplier, smartSplit, innerGap, outerGaps, singleWindowMode, minWindowSize, windowInset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultSplitRatio = try container.decodeIfPresent(CGFloat.self, forKey: .defaultSplitRatio) ?? 1.0
        self.splitWidthMultiplier = try container.decodeIfPresent(CGFloat.self, forKey: .splitWidthMultiplier) ?? 1.0
        self.smartSplit = try container.decodeIfPresent(Bool.self, forKey: .smartSplit) ?? true
        self.innerGap = try container.decodeIfPresent(CGFloat.self, forKey: .innerGap) ?? 8.0
        self.outerGaps = try container.decodeIfPresent(GapInsets.self, forKey: .outerGaps) ?? GapInsets(all: 8.0)
        self.singleWindowMode = try container.decodeIfPresent(SingleWindowMode.self, forKey: .singleWindowMode) ?? .fullscreen
        self.minWindowSize = try container.decodeIfPresent(CGSize.self, forKey: .minWindowSize) ?? CGSize(width: 50, height: 50)
        self.windowInset = try container.decodeIfPresent(CGFloat.self, forKey: .windowInset) ?? 0.0
    }

    /// Snappy default settings matching Hyprland dwindle defaults.
    public static let `default` = DwindleSettings()
}
