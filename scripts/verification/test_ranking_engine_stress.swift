import Foundation

@main
struct RankingStressTest {
    static func main() async {
        print("=== STRESS TESTING OmniSpotlightRankingEngine ===")
        let engine = OmniSpotlightRankingEngine()

        // 1. Length Penalty Edge Cases
        print("\n--- Test 1: Length Penalty ---")
        let lp1 = await engine.lengthPenalty(length: 10, refLength: 10, penaltyStrength: 0.1)
        assert(lp1 == 1.0, "Expected 1.0 for equal length")
        
        let lp2 = await engine.lengthPenalty(length: 5, refLength: 10, penaltyStrength: 0.1)
        assert(lp2 == 1.0, "Expected 1.0 for shorter length")
        
        let lp3 = await engine.lengthPenalty(length: 10, refLength: 0, penaltyStrength: 0.1)
        assert(lp3 == 1.0, "Expected 1.0 for zero refLength")
        
        let lp4 = await engine.lengthPenalty(length: 100, refLength: 10, penaltyStrength: 0.1)
        let expectedLp4 = 1.0 / (1.0 + 0.1 * logf(10.0))
        assert(abs(lp4 - expectedLp4) < 1e-5, "Mismatch in length penalty")
        print("PASS: Length penalty edge cases verified (equal, short, zero ref, decay).")

        // 2. Availability Normalization Edge Cases
        print("\n--- Test 2: Availability Normalization ---")
        let avZero = await engine.availability(matchedWeightSum: 0, totalWeightSum: 0)
        assert(avZero == 1.0, "Expected 1.0 for totalWeightSum == 0")

        let avMin = await engine.availability(matchedWeightSum: 0, totalWeightSum: 100)
        assert(abs(avMin - 0.70) < 1e-5, "Expected 0.70 baseline availability")

        let avMax = await engine.availability(matchedWeightSum: 100, totalWeightSum: 100)
        assert(abs(avMax - 1.0) < 1e-5, "Expected 1.0 for full match")

        let avOver = await engine.availability(matchedWeightSum: 150, totalWeightSum: 100)
        assert(abs(avOver - 1.0) < 1e-5, "Expected 1.0 clamped for over match")
        print("PASS: Availability normalization verified (zero, min 0.70, max 1.0, clamping).")

        // 3. Freshness Score Verification
        print("\n--- Test 3: Sigmoidal Hill Freshness Score ---")
        let now = Date()
        let fresh0 = await engine.computeFreshnessScore(modificationDate: now, currentTime: now)
        assert(abs(fresh0 - 0.65) < 1e-5, "Expected 0.65 at t=0 (fresh)")

        let pivotDate = now.addingTimeInterval(-120.0 * 86400.0)
        let freshPivot = await engine.computeFreshnessScore(modificationDate: pivotDate, currentTime: now)
        assert(abs(freshPivot - 0.50) < 1e-5, "Expected 0.50 at pivot (120 days)")

        let ancientDate = now.addingTimeInterval(-4000.0 * 86400.0)
        let freshAncient = await engine.computeFreshnessScore(modificationDate: ancientDate, currentTime: now)
        assert(freshAncient >= 0.35 && freshAncient <= 0.36, "Expected ~0.35 for 10-year capped date")
        print("PASS: Sigmoidal Hill Freshness verified (0d -> 0.65, 120d -> 0.50, ancient -> 0.35).")

        // 4. Bayesian Engagement Frecency Verification
        print("\n--- Test 4: Bayesian Engagement Frecency ---")
        let engEmpty = await engine.computeEngagementScore(launchDates: [], queryMatches: 0, totalLaunches: 0)
        assert(abs(engEmpty - Float(0.709805)) < 1e-5, "Expected baseline 0.709805 for empty launches")

        let engRecent = await engine.computeEngagementScore(launchDates: [now], queryMatches: 5, totalLaunches: 5, currentTime: now)
        assert(abs(engRecent - 0.8549025) < 1e-4, "Mismatch in recent engagement score: \(engRecent)")
        print("PASS: Bayesian Engagement Frecency verified (empty baseline, blended confidence).")

        // 5. Top-Hit Deterministic Tie-Breaker Verification
        print("\n--- Test 5: Top-Hit Deterministic Tie-Breaker ---")
        let cExact = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "1", displayName: "App", score: 0.5, exactLaunchStringMatched: true, isDockApp: false, isRootVolume: false, lastUsedDate: nil
        )
        let cNotExact = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "2", displayName: "App", score: 0.9, exactLaunchStringMatched: false, isDockApp: true, isRootVolume: true, lastUsedDate: now
        )
        let r1a = await engine.breakTie(candidateA: cExact, candidateB: cNotExact)
        let r1b = await engine.breakTie(candidateA: cNotExact, candidateB: cExact)
        assert(r1a == true, "Priority 1 failed")
        assert(r1b == false, "Priority 1 anti-symmetry failed")

        let cDock = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "3", displayName: "App", score: 0.5, exactLaunchStringMatched: false, isDockApp: true, isRootVolume: false, lastUsedDate: nil
        )
        let cNotDock = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "4", displayName: "App", score: 0.9, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: true, lastUsedDate: now
        )
        let r2 = await engine.breakTie(candidateA: cDock, candidateB: cNotDock)
        assert(r2 == true, "Priority 2 failed")

        let cRoot = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "5", displayName: "App", score: 0.5, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: true, lastUsedDate: nil
        )
        let cNotRoot = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "6", displayName: "App", score: 0.9, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: now
        )
        let r3 = await engine.breakTie(candidateA: cRoot, candidateB: cNotRoot)
        assert(r3 == true, "Priority 3 failed")

        let cScoreHigh = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "7", displayName: "App", score: 0.8, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: nil
        )
        let cScoreLow = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "8", displayName: "App", score: 0.7, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: nil
        )
        let r4 = await engine.breakTie(candidateA: cScoreHigh, candidateB: cScoreLow)
        assert(r4 == true, "Priority 4 failed")

        let cDateNew = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "9", displayName: "App", score: 0.8, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: now
        )
        let cDateOld = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "10", displayName: "App", score: 0.8, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: now.addingTimeInterval(-100)
        )
        let r5 = await engine.breakTie(candidateA: cDateNew, candidateB: cDateOld)
        assert(r5 == true, "Priority 5 failed")

        let cAlphaA = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "11", displayName: "Apple", score: 0.8, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: now
        )
        let cAlphaB = OmniSpotlightRankingEngine.ScoredCandidate(
            id: "12", displayName: "Banana", score: 0.8, exactLaunchStringMatched: false, isDockApp: false, isRootVolume: false, lastUsedDate: now
        )
        let r6a = await engine.breakTie(candidateA: cAlphaA, candidateB: cAlphaB)
        let r6b = await engine.breakTie(candidateA: cAlphaB, candidateB: cAlphaA)
        assert(r6a == true, "Priority 6 failed")
        assert(r6b == false, "Priority 6 failed")

        // Strict Weak Ordering: irreflexivity
        let rIrr = await engine.breakTie(candidateA: cAlphaA, candidateB: cAlphaA)
        assert(rIrr == false, "Irreflexivity check failed")
        print("PASS: Top-Hit Deterministic Tie-Breaker verified across all 6 tiers and strict weak ordering.")

        print("\nALL RANKING ENGINE STRESS TESTS PASSED SUCCESSFULLY.")
    }
}
