import Foundation

@main
struct SuggestionsEngineFlawTester {
    static func main() async {
        print("=== EMPIRICAL CHALLENGER: OmniSpotlightFileSuggestionsEngine Audit ===")

        let engine = OmniSpotlightFileSuggestionsEngine()
        
        // 1. Test Zero-Query suggestions
        print("\n--- Test 1: loadZeroQuerySuggestions ---")
        let row = await engine.loadZeroQuerySuggestions(limit: 7)
        print("ZeroQuery Suggestions count:", row.items.count)
        for item in row.items {
            print("  Suggested: \(item.displayName) -> \(item.url.path) (Score: \(item.frecencyScore), Source: \(item.sourceKind.rawValue))")
        }

        // 2. Test Active-Query filtering
        print("\n--- Test 2: filterSuggestions ---")
        let activeRow = await engine.filterSuggestions(query: "swift", limit: 7)
        print("ActiveQuery Suggestions count:", activeRow.items.count)

        // 3. Test Biome parsing coverage
        print("\n--- Test 3: DocumentInteraction Biome Stream Inspection ---")
        let streamPath = NSString(string: "~/Library/Biome/streams/restricted/App.DocumentInteraction/local").expandingTildeInPath
        if let files = FileManager.default.enumerator(atPath: streamPath) {
            var segs: [String] = []
            while let f = files.nextObject() as? String {
                if !f.contains("tombstone") && !f.hasSuffix("lock") {
                    segs.append((streamPath as NSString).appendingPathComponent(f))
                }
            }
            print("Found \(segs.count) DocumentInteraction SEGB segments on host.")
        }
    }
}
