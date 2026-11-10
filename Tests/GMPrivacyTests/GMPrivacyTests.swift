import XCTest
@testable import GMPrivacy

final class GMPrivacyTests: XCTestCase {
    private final class Recorder {
        var values: [Bool] = []
    }

    private var suiteName = ""
    private var defaults: UserDefaults?

    override func setUp() {
        super.setUp()
        suiteName = "GMPrivacyTests.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)
        defaults = suite
        if let suite {
            GMPrivacy.defaults = suite
        }
        GMPrivacy.removeAllObservers()
    }

    override func tearDown() {
        GMPrivacy.removeAllObservers()
        defaults?.removePersistentDomain(forName: suiteName)
        GMPrivacy.defaults = .standard
        super.tearDown()
    }

    func testDefaultIsNotOptedOut() {
        XCTAssertFalse(GMPrivacy.doNotSell)
    }

    func testValueIsPersistedUnderThePrivateKey() {
        GMPrivacy.doNotSell = true

        XCTAssertTrue(GMPrivacy.doNotSell)
        XCTAssertEqual(defaults?.bool(forKey: GMPrivacy.storageKey), true)
    }

    func testObserverIsNotifiedOnChangesOnly() {
        let recorder = Recorder()
        GMPrivacy.observeDoNotSell { recorder.values.append($0) }

        GMPrivacy.doNotSell = true
        GMPrivacy.doNotSell = true // same value: no notification
        GMPrivacy.doNotSell = false

        XCTAssertEqual(recorder.values, [true, false])
    }

    func testCancelledObserverIsNotNotified() {
        let recorder = Recorder()
        let observation = GMPrivacy.observeDoNotSell { recorder.values.append($0) }

        GMPrivacy.doNotSell = true
        observation.cancel()
        GMPrivacy.doNotSell = false

        XCTAssertEqual(recorder.values, [true])
    }
}
