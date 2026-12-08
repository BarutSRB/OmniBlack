import Foundation

@main
struct AppEngineLiveTest {
    static func main() async {
        print("=== TESTING OmniSpotlightApplicationEngine LIVE ===")
        let engine = await OmniSpotlightApplicationEngine.create()

        let allApps = await engine.getAllApplications()
        print("Total registered applications discovered:", allApps.count)
        assert(allApps.count > 0, "No applications discovered via LaunchServices!")

        // Test search
        let safariResults = await engine.searchApplications(query: "Safari")
        print("Safari search results count:", safariResults.count)
        for app in safariResults {
            print("  - DisplayName: \(app.displayName), BundleID: \(app.bundleIdentifier), Path: \(app.bundleURL.path)")
        }
        assert(safariResults.contains { $0.bundleIdentifier == "com.apple.Safari" }, "Safari not found!")

        // Test multi-locale names
        let calc = await engine.findApplication(bundleID: "com.apple.calculator")
        if let c = calc {
            print("Calculator DisplayName: \(c.displayName)")
            print("Calculator Localized Names count: \(c.localizedNames.count)")
            assert(c.localizedNames.count > 0, "No localized names for Calculator!")
        }

        print("\nALL APPLICATION ENGINE LIVE TESTS PASSED.")
    }
}
