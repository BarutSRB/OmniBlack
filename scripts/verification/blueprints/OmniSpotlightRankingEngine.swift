import Foundation

// MARK: - Exact Mathematical Ranking Engine (Actor-Isolated)

public actor OmniSpotlightRankingEngine {
    // Reference parameters extracted from SpotlightServices.framework SSMixedRankingConfig
    public let displayNameWeight: Float = 9.0
    public let altNameWeight: Float = 9.0
    public let pathWeight: Float = 7.0
    public let initialsWeight: Float = 6.0
    public let authorsWeight: Float = 6.0
    public let titleWeight: Float = 5.5
    public let descriptionWeight: Float = 4.0
    public let fsNameWeight: Float = 2.0
    public let snippetWeight: Float = 2.0

    public let exactMatchBonus: Float = 0.30
    public let coverageBonus: Float = 0.30
    public let prefixStartBonus: Float = 0.18
    public let phraseBonus: Float = 0.12
    public let availabilityBase: Float = 0.70
    public let availabilityPower: Float = 0.80

    public let engagementDecayRate: Double = 4.407987e-08 // half-life ~182 days
    public let engagementConfidencePoints: Double = 5.0
    public let engagementBaseline: Double = 0.709805

    public let freshnessPivotPointDays: Double = 120.0
    public let freshnessPower: Double = 1.50
    public let freshnessStrength: Double = 0.30
    public let freshnessDecayRate: Double = 2.674179e-07 // half-life ~30 days

    public let topHitThreshold: Float = 0.90
    public let spellCorrectionMinLen: Int = 4

    public init() {}

    // MARK: - Logarithmic Field Length Penalty: 1.0 / (1.0 + P * ln(L / L_ref))

    public func lengthPenalty(length: Int, refLength: Int, penaltyStrength: Float) -> Float {
        guard length > refLength, refLength > 0 else { return 1.0 }
        let ratio = Float(length) / Float(refLength)
        return 1.0 / (1.0 + penaltyStrength * logf(ratio))
    }

    // MARK: - Field Availability Normalization: 0.70 + 0.30 * R^0.80

    public func availability(matchedWeightSum: Float, totalWeightSum: Float) -> Float {
        guard totalWeightSum > 0 else { return 1.0 }
        let r = max(0.0, min(1.0, matchedWeightSum / totalWeightSum))
        return availabilityBase + (1.0 - availabilityBase) * powf(r, availabilityPower)
    }

    // MARK: - Bayesian Engagement Frecency Decay

    public func computeEngagementScore(
        launchDates: [Date],
        queryMatches: Int,
        totalLaunches: Int,
        currentTime: Date = Date()
    ) -> Float {
        guard !launchDates.isEmpty else { return Float(engagementBaseline) }

        let confidenceWeight = Double(queryMatches) / (Double(totalLaunches) + engagementConfidencePoints)
        var accumulated: Double = 0.0

        for date in launchDates {
            let deltaT = max(0.0, currentTime.timeIntervalSince(date))
            let decayed = max(0.0, min(1.0, exp(-engagementDecayRate * deltaT)))
            accumulated += (confidenceWeight * decayed) + ((1.0 - confidenceWeight) * engagementBaseline)
        }

        return Float(accumulated / Double(launchDates.count))
    }

    // MARK: - Sigmoidal Hill Freshness Power Law

    public func computeFreshnessScore(modificationDate: Date, currentTime: Date = Date()) -> Double {
        let deltaSeconds = max(0.0, currentTime.timeIntervalSince(modificationDate))
        let days = min(1825.0, deltaSeconds / 86400.0) // 5 years cap per 0x1cf1c01b4
        let hill = 1.0 / (1.0 + pow(days / freshnessPivotPointDays, freshnessPower))
        return 0.5 + freshnessStrength * (hill - 0.5)
    }

    // MARK: - Composite Score Combiner

    public func combineScores(
        textScore: Float,
        engagementScore: Float,
        freshnessScore: Double,
        contextScore: Float = 0.0,
        resultTypeScore: Float = 0.0
    ) -> Float {
        Float(Double(textScore) + Double(engagementScore) + freshnessScore + Double(contextScore) + Double(resultTypeScore))
    }

    // MARK: - Top-Hit Tie-Breaking Hierarchy

    public struct ScoredCandidate: Sendable {
        public let id: String
        public let displayName: String
        public let score: Float
        public let exactLaunchStringMatched: Bool
        public let isDockApp: Bool
        public let isRootVolume: Bool
        public let lastUsedDate: Date?

        public init(
            id: String,
            displayName: String,
            score: Float,
            exactLaunchStringMatched: Bool,
            isDockApp: Bool,
            isRootVolume: Bool,
            lastUsedDate: Date?
        ) {
            self.id = id
            self.displayName = displayName
            self.score = score
            self.exactLaunchStringMatched = exactLaunchStringMatched
            self.isDockApp = isDockApp
            self.isRootVolume = isRootVolume
            self.lastUsedDate = lastUsedDate
        }
    }

    public func breakTie(candidateA: ScoredCandidate, candidateB: ScoredCandidate) -> Bool {
        // Priority 1: Exact Launch String Match
        if candidateA.exactLaunchStringMatched != candidateB.exactLaunchStringMatched {
            return candidateA.exactLaunchStringMatched
        }

        // Priority 2: Dock App Pinned
        if candidateA.isDockApp != candidateB.isDockApp {
            return candidateA.isDockApp
        }

        // Priority 3: Root Volume Application
        if candidateA.isRootVolume != candidateB.isRootVolume {
            return candidateA.isRootVolume
        }

        // Priority 4: Composite Score Float Comparison (fcmp d8, d0 against epsilon = 2^-23)
        let delta = candidateA.score - candidateB.score
        let epsilon: Float = 1.1920929e-7 // IEEE 754 single-precision machine epsilon (2^-23)
        if abs(delta) >= epsilon {
            return candidateA.score > candidateB.score
        }

        // Priority 5: Most Recent Used Date
        let dateA = candidateA.lastUsedDate?.timeIntervalSinceReferenceDate ?? 0.0
        let dateB = candidateB.lastUsedDate?.timeIntervalSinceReferenceDate ?? 0.0
        if abs(dateA - dateB) > 1.0 {
            return dateA > dateB
        }

        // Priority 6: Localized Alphabetical Fallback
        return candidateA.displayName.localizedCaseInsensitiveCompare(candidateB.displayName) == .orderedAscending
    }
}
