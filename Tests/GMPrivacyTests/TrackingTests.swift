import AppTrackingTransparency
import UIKit
import XCTest
@testable import GMPrivacy

final class TrackingTests: XCTestCase {
    /// Stands in for `ATTrackingManager.trackingAuthorizationStatus`.
    private final class FakeSystem: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: ATTrackingManager.AuthorizationStatus

        init(_ status: ATTrackingManager.AuthorizationStatus) {
            stored = status
        }

        var status: ATTrackingManager.AuthorizationStatus {
            get { lock.lock(); defer { lock.unlock() }; return stored }
            set { lock.lock(); stored = newValue; lock.unlock() }
        }
    }

    private final class Recorder {
        var statuses: [ATTrackingManager.AuthorizationStatus] = []
    }

    private var system = FakeSystem(.notDetermined)

    override func setUp() {
        super.setUp()
        system = FakeSystem(.notDetermined)
        let system = self.system
        GMPrivacy.resetATTForTests { system.status }
    }

    override func tearDown() {
        GMPrivacy.resetATTForTests(reader: TrackingMonitor.systemReader)
        super.tearDown()
    }

    func testStatusIsReadFromTheSystem() {
        XCTAssertEqual(GMPrivacy.attStatus, .notDetermined)
        XCTAssertFalse(GMPrivacy.isATTResolved)

        system.status = .denied

        XCTAssertEqual(GMPrivacy.attStatus, .denied)
        XCTAssertTrue(GMPrivacy.isATTResolved)
    }

    func testReportNotifiesOnChangesOnly() {
        let recorder = Recorder()
        GMPrivacy.observeATTStatus { recorder.statuses.append($0) }

        GMPrivacy.reportATTStatus(.authorized)
        GMPrivacy.reportATTStatus(.authorized) // same answer: no notification
        GMPrivacy.reportATTStatus(.denied)

        XCTAssertEqual(recorder.statuses, [.authorized, .denied])
    }

    func testEveryObserverIsNotified() {
        let first = Recorder()
        let second = Recorder()
        GMPrivacy.observeATTStatus { first.statuses.append($0) }
        GMPrivacy.observeATTStatus { second.statuses.append($0) }

        GMPrivacy.reportATTStatus(.authorized)

        XCTAssertEqual(first.statuses, [.authorized])
        XCTAssertEqual(second.statuses, [.authorized])
    }

    func testBecomingActiveRereadsTheSystemValue() {
        let recorder = Recorder()
        GMPrivacy.observeATTStatus { recorder.statuses.append($0) }

        system.status = .denied
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)

        XCTAssertEqual(recorder.statuses, [.denied])
    }

    func testCancelledObserverIsNotNotified() {
        let recorder = Recorder()
        let observation = GMPrivacy.observeATTStatus { recorder.statuses.append($0) }

        GMPrivacy.reportATTStatus(.authorized)
        observation.cancel()
        GMPrivacy.reportATTStatus(.denied)

        XCTAssertEqual(recorder.statuses, [.authorized])
    }
}
