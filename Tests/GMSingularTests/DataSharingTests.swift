import XCTest
@testable import GMPrivacy
@testable import GMSingular

final class DataSharingTests: XCTestCase {
    private final class RecordingSingularUserSetter: SingularUserSetting {
        var customUserIds: [String] = []
        var limitDataSharingValues: [Bool] = []

        func setCustomUserId(_ id: String) {
            customUserIds.append(id)
        }

        func limitDataSharing(_ shouldLimit: Bool) {
            limitDataSharingValues.append(shouldLimit)
        }
    }

    private final class InMemoryKeychainStore: KeychainStoring {
        var items: [String: String] = [:]

        func string(forKey key: String) throws -> String? { items[key] }
        func set(_ string: String, forKey key: String) throws { items[key] = string }
        func deleteItem(forKey key: String) throws { items[key] = nil }
    }

    private enum Timing {
        static let observerDelivery: TimeInterval = 2
        static let pollInterval: UInt64 = 20_000_000 // 20 ms
    }

    private var suiteName = ""
    private var defaults: UserDefaults?

    override func setUp() {
        super.setUp()
        suiteName = "DataSharingTests.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)
        defaults = suite
        if let suite {
            GMPrivacy.defaults = suite
        }
        GMPrivacy.removeAllObservers()
        GMPrivacy.resetATTForTests { .notDetermined }
    }

    override func tearDown() {
        GMPrivacy.removeAllObservers()
        GMPrivacy.resetATTForTests(reader: TrackingMonitor.systemReader)
        defaults?.removePersistentDomain(forName: suiteName)
        GMPrivacy.defaults = .standard
        super.tearDown()
    }

    private func makeClient(setter: RecordingSingularUserSetter) -> GMSingularClient {
        GMSingularClient(singularUserSetter: setter, keychainStore: InMemoryKeychainStore())
    }

    func testSharingIsLimitedUnlessAuthorizedAndNotOptedOut() {
        GMPrivacy.doNotSell = false

        XCTAssertFalse(GMSingularClient.shouldLimitDataSharing(trackingStatus: .authorized))
        for status in [TrackingAuthorizationStatus.denied, .restricted, .notDetermined, .unavailable] {
            XCTAssertTrue(GMSingularClient.shouldLimitDataSharing(trackingStatus: status), "\(status)")
        }
    }

    func testDoNotSellLimitsSharingEvenWhenAuthorized() {
        GMPrivacy.doNotSell = true

        XCTAssertTrue(GMSingularClient.shouldLimitDataSharing(trackingStatus: .authorized))
    }

    func testApplyDataSharingForwardsTheDecisionToSingular() async {
        let setter = RecordingSingularUserSetter()
        let client = makeClient(setter: setter)
        GMPrivacy.doNotSell = false

        await client.applyDataSharing(trackingStatus: .authorized)
        await client.applyDataSharing(trackingStatus: .denied)

        XCTAssertEqual(setter.limitDataSharingValues, [false, true])
    }

    func testFlippingTheSwitchReappliesTheDecision() async {
        let setter = RecordingSingularUserSetter()
        let client = makeClient(setter: setter)
        GMPrivacy.doNotSell = false
        await client.observePrivacyChangesIfNeeded()

        GMPrivacy.doNotSell = true

        let deadline = Date().addingTimeInterval(Timing.observerDelivery)
        while setter.limitDataSharingValues.isEmpty, Date() < deadline {
            try? await Task.sleep(nanoseconds: Timing.pollInterval)
        }
        XCTAssertEqual(setter.limitDataSharingValues, [true])
    }

    func testChangingTheTrackingAnswerReappliesTheDecision() async {
        let setter = RecordingSingularUserSetter()
        let client = makeClient(setter: setter)
        GMPrivacy.doNotSell = false
        GMPrivacy.resetATTForTests { .authorized }
        await client.observePrivacyChangesIfNeeded()

        GMPrivacy.reportATTStatus(.denied)

        let deadline = Date().addingTimeInterval(Timing.observerDelivery)
        while setter.limitDataSharingValues.isEmpty, Date() < deadline {
            try? await Task.sleep(nanoseconds: Timing.pollInterval)
        }
        XCTAssertEqual(setter.limitDataSharingValues, [true])
    }
}
