import XCTest
@testable import LojoMailCore

final class AppearanceTests: XCTestCase {
    func testAppearanceDefaultsToSystemAndPersists() {
        let name = "lojo.appearance.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)
        let store = defaults ?? UserDefaults.standard
        store.removePersistentDomain(forName: name)
        store.removeObject(forKey: AppearancePreference.storageKey)

        XCTAssertEqual(AppearancePreference.load(from: store), .system)
        XCTAssertEqual(AppearancePreference.allCases.map(\.title), ["System", "Light", "Dark"])

        AppearancePreference.dark.save(to: store)
        XCTAssertEqual(store.string(forKey: AppearancePreference.storageKey), AppearancePreference.dark.rawValue)
        XCTAssertEqual(AppearancePreference.load(from: store), .dark)

        AppearancePreference.light.save(to: store)
        XCTAssertEqual(AppearancePreference.load(from: store), .light)

        store.set("nope", forKey: AppearancePreference.storageKey)
        XCTAssertEqual(AppearancePreference.load(from: store), .system)

        store.removeObject(forKey: AppearancePreference.storageKey)
    }
}
