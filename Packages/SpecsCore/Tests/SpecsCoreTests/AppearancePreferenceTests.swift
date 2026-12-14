import Testing
@testable import SpecsCore

struct AppearancePreferenceTests {
    @Test(arguments: AppearancePreference.allCases)
    func explicitChoiceSurvivesRoundTrip(_ choice: AppearancePreference) {
        #expect(AppearancePreference(storedValue: choice.rawValue) == choice)
    }

    @Test(arguments: [nil, "", "sepia", "LIGHT", " dark "] as [String?])
    func invalidOrMissingPreferenceFallsBackToSystem(_ storedValue: String?) {
        #expect(AppearancePreference(storedValue: storedValue) == .system)
    }

    @Test func persistedValuesRemainCompatible() {
        #expect(AppearancePreference.allCases.map(\.rawValue) == ["system", "light", "dark"])
    }
}
