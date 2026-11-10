import AppTrackingTransparency
import XCTest
@testable import GMPrivacy

final class ParticipantTests: XCTestCase {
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

    private final class FakeParticipant: PrivacyParticipant {
        var received: [PrivacyChoices] = []
        var threads: [Bool] = []

        func apply(_ choices: PrivacyChoices) {
            received.append(choices)
            threads.append(Thread.isMainThread)
        }
    }

    private final class FakeGatedSDK: PrivacyGatedSDK {
        var isStarted = false
        var starts = 0
        var restricts = 0

        func start() {
            isStarted = true
            starts += 1
        }

        func restrict() {
            restricts += 1
        }
    }

    private var suiteName = ""
    private var defaults: UserDefaults?
    private var system = FakeSystem(.notDetermined)

    override func setUp() {
        super.setUp()
        suiteName = "ParticipantTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        if let defaults {
            GMPrivacy.defaults = defaults
        }
        system = FakeSystem(.notDetermined)
        let system = self.system
        GMPrivacy.resetATTForTests { system.status }
        GMPrivacy.removeAllObservers()
        MainActor.assumeIsolated { GMPrivacy.removeAllParticipants() }
    }

    override func tearDown() {
        MainActor.assumeIsolated { GMPrivacy.removeAllParticipants() }
        GMPrivacy.removeAllObservers()
        GMPrivacy.resetATTForTests(reader: TrackingMonitor.systemReader)
        defaults?.removePersistentDomain(forName: suiteName)
        GMPrivacy.defaults = .standard
        super.tearDown()
    }

    @MainActor
    func testRegistrationAppliesTheCurrentChoicesAtOnce() {
        system.status = .denied
        GMPrivacy.doNotSell = true
        let participant = FakeParticipant()

        GMPrivacy.register(participant)

        XCTAssertEqual(participant.received, [PrivacyChoices(doNotSell: true, attStatus: .denied)])
        XCTAssertEqual(participant.threads, [true])
    }

    @MainActor
    func testSwitchChangesReachEveryParticipantInOrder() {
        let first = FakeParticipant()
        let second = FakeParticipant()
        GMPrivacy.register(first)
        GMPrivacy.register(second)

        GMPrivacy.doNotSell = true
        GMPrivacy.doNotSell = true // same value: nothing
        GMPrivacy.doNotSell = false

        XCTAssertEqual(first.received.map(\.doNotSell), [false, true, false])
        XCTAssertEqual(second.received.map(\.doNotSell), [false, true, false])
        XCTAssertEqual(GMPrivacy.participantNames, ["FakeParticipant", "FakeParticipant"])
    }

    @MainActor
    func testATTReportedOffTheMainThreadIsAppliedOnTheMainThread() {
        let participant = FakeParticipant()
        GMPrivacy.register(participant)
        let system = self.system

        DispatchQueue.global().async {
            system.status = .authorized
            GMPrivacy.reportATTStatus(.authorized)
        }

        let applied = expectation(description: "applied on main")
        applied.assertForOverFulfill = false
        let poll = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated {
                if participant.received.count == 2 { applied.fulfill() }
            }
        }
        wait(for: [applied], timeout: 2)
        poll.invalidate()

        XCTAssertEqual(participant.received.last?.attStatus, .authorized)
        XCTAssertEqual(participant.threads, [true, true])
    }

    @MainActor
    func testCancelledParticipantStopsReceiving() {
        let participant = FakeParticipant()
        let token = GMPrivacy.register(participant)

        token.cancel()
        let removed = expectation(description: "removed")
        DispatchQueue.main.async { removed.fulfill() }
        wait(for: [removed], timeout: 1)
        GMPrivacy.doNotSell = true

        XCTAssertEqual(participant.received.count, 1)
        XCTAssertEqual(GMPrivacy.participantNames, [])
    }

    @MainActor
    func testGatedSDKStartsOnceAfterTheATTAnswerAndIsRestrictedWhenTheSwitchTurnsOn() {
        let sdk = FakeGatedSDK()
        GMPrivacy.register(sdk)
        XCTAssertEqual(sdk.starts, 0, "nothing before the ATT answer")

        system.status = .denied
        GMPrivacy.reportATTStatus(.denied)
        XCTAssertEqual(sdk.starts, 1, "any answer starts it")

        system.status = .authorized
        GMPrivacy.reportATTStatus(.authorized)
        XCTAssertEqual(sdk.starts, 1, "never twice")
        XCTAssertEqual(sdk.restricts, 0)

        GMPrivacy.doNotSell = true
        XCTAssertEqual(sdk.restricts, 1)

        GMPrivacy.doNotSell = false
        XCTAssertEqual(sdk.restricts, 1, "turning the switch off waits for the next launch")
        XCTAssertEqual(sdk.starts, 1)
    }

    @MainActor
    func testGatedSDKDoesNotStartWhileTheSwitchIsOn() {
        GMPrivacy.doNotSell = true
        system.status = .authorized
        let sdk = FakeGatedSDK()

        GMPrivacy.register(sdk)
        XCTAssertEqual(sdk.starts, 0)

        GMPrivacy.doNotSell = false
        XCTAssertEqual(sdk.starts, 1, "switch off with the answer known: starts now")
    }

    @MainActor
    func testWritesOneLogLinePerStep() {
        var lines: [String] = []
        PrivacyLog.sink = { lines.append($0) }
        defer { PrivacyLog.sink = nil }

        let sdk = FakeGatedSDK()
        GMPrivacy.register(sdk)
        system.status = .authorized
        GMPrivacy.reportATTStatus(.authorized)
        GMPrivacy.doNotSell = true

        XCTAssertEqual(lines, [
            "[GMPrivacy] [Coordinator] register FakeGatedSDK (doNotSell: false, att: notDetermined)",
            "[GMPrivacy] [ATT] status = authorized",
            "[GMPrivacy] [Coordinator] apply FakeGatedSDK (doNotSell: false, att: authorized)",
            "[GMPrivacy] [FakeGatedSDK] start",
            "[GMPrivacy] [Switch] doNotSell = true",
            "[GMPrivacy] [Coordinator] apply FakeGatedSDK (doNotSell: true, att: authorized)",
            "[GMPrivacy] [FakeGatedSDK] restrict",
        ])
    }

    @MainActor
    func testClosureParticipantIsListedByName() {
        var seen: [Bool] = []
        GMPrivacy.register(name: "Firebase") { seen.append($0.allowsPersonalizedAds) }
        system.status = .authorized
        GMPrivacy.reportATTStatus(.authorized)

        XCTAssertEqual(seen, [false, true])
        XCTAssertEqual(GMPrivacy.participantNames, ["Firebase"])
    }
}
