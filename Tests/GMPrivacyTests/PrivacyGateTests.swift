import AppTrackingTransparency
import XCTest
@testable import GMPrivacy

final class PrivacyGateTests: XCTestCase {
    private func choices(
        doNotSell: Bool,
        att: ATTrackingManager.AuthorizationStatus
    ) -> PrivacyChoices {
        PrivacyChoices(doNotSell: doNotSell, attStatus: att)
    }

    func testNothingHappensBeforeTheATTAnswer() {
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: false, att: .notDetermined), isStarted: false), .nothing)
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: true, att: .notDetermined), isStarted: false), .nothing)
    }

    func testStartsOnAnyATTAnswerWhileTheSwitchIsOff() {
        for status in [ATTrackingManager.AuthorizationStatus.authorized, .denied, .restricted] {
            XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: false, att: status), isStarted: false), .start, "\(status)")
        }
    }

    func testDoesNotStartWhileTheSwitchIsOn() {
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: true, att: .authorized), isStarted: false), .nothing)
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: true, att: .denied), isStarted: false), .nothing)
    }

    func testRestrictsARunningSDKWhenTheSwitchIsOn() {
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: true, att: .authorized), isStarted: true), .restrict)
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: true, att: .denied), isStarted: true), .restrict)
    }

    func testLeavesARunningSDKAloneWhileTheSwitchIsOff() {
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: false, att: .authorized), isStarted: true), .nothing)
        XCTAssertEqual(PrivacyGate.action(for: choices(doNotSell: false, att: .notDetermined), isStarted: true), .nothing)
    }

    func testDerivedFlags() {
        let open = choices(doNotSell: false, att: .authorized)
        XCTAssertTrue(open.isATTResolved)
        XCTAssertTrue(open.allowsAdvertisingSDKs)
        XCTAssertTrue(open.allowsPersonalizedAds)

        let denied = choices(doNotSell: false, att: .denied)
        XCTAssertTrue(denied.allowsAdvertisingSDKs)
        XCTAssertFalse(denied.allowsPersonalizedAds)

        let optedOut = choices(doNotSell: true, att: .authorized)
        XCTAssertFalse(optedOut.allowsAdvertisingSDKs)
        XCTAssertFalse(optedOut.allowsPersonalizedAds)

        let pending = choices(doNotSell: false, att: .notDetermined)
        XCTAssertFalse(pending.isATTResolved)
        XCTAssertFalse(pending.allowsAdvertisingSDKs)
    }
}
