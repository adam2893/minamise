import XCTest
@testable import Minamise

final class AppLanguageTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "AppLanguageTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaultsToSystem() {
        XCTAssertEqual(AppLanguage.stored(in: defaults), .system)
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?[AppLanguage.appleLanguagesKey])
    }

    func testApplyOverridePersistsLanguageAndAppleLanguages() {
        AppLanguage.french.apply(to: defaults)

        XCTAssertEqual(defaults.string(forKey: AppLanguage.storageKey), "fr-FR")
        XCTAssertEqual(defaults.stringArray(forKey: AppLanguage.appleLanguagesKey), ["fr-FR"])
        XCTAssertEqual(AppLanguage.stored(in: defaults), .french)
    }

    func testApplySystemClearsBothKeys() {
        AppLanguage.japanese.apply(to: defaults)
        AppLanguage.system.apply(to: defaults)

        let persisted = defaults.persistentDomain(forName: suiteName)
        XCTAssertNil(persisted?[AppLanguage.storageKey])
        XCTAssertNil(persisted?[AppLanguage.appleLanguagesKey])
        XCTAssertEqual(AppLanguage.stored(in: defaults), .system)
    }

    func testEveryOptionHasUniqueIdentifier() {
        let ids = AppLanguage.allCases.map(\.id)
        XCTAssertEqual(Set(ids).count, AppLanguage.allCases.count)
    }
}
