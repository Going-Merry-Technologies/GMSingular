import XCTest
@testable import GMBotsi

final class BotsiDeviceTests: XCTestCase {
    func testLocaleCodeUsesLanguageAndRegionOnly() {
        XCTAssertEqual(BotsiDevice.localeCode(for: Locale(identifier: "en_US")), "en_US")
        XCTAssertEqual(BotsiDevice.localeCode(for: Locale(identifier: "pt-BR@calendar=buddhist")), "pt_BR")
        XCTAssertEqual(BotsiDevice.localeCode(for: Locale(identifier: "en")), "en")
    }

    func testCurrentDeviceFillsTheRequiredFields() {
        let device = BotsiDevice.current

        XCTAssertFalse(device.model.isEmpty)
        XCTAssertFalse(device.appVersion.isEmpty)
        XCTAssertTrue(["ios", "ipados"].contains(device.platform))
        XCTAssertNotNil(device.os.range(of: #"^(iOS|iPadOS) \d+\.\d+$"#, options: .regularExpression))
    }
}

final class BotsiProfileStoreTests: XCTestCase {
    func testProfileSurvivesANewStoreInstance() throws {
        let suiteName = "GMBotsiTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let stored = StoredBotsiProfile(publicKey: "key", appUserId: "user-1", profileId: "profile-1")

        XCTAssertNil(UserDefaultsBotsiProfileStore(defaults: defaults).load())
        UserDefaultsBotsiProfileStore(defaults: defaults).save(stored)

        XCTAssertEqual(UserDefaultsBotsiProfileStore(defaults: defaults).load(), stored)
    }
}
