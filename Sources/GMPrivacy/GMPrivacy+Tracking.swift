import Foundation

#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - App Tracking Transparency state
//
// iOS posts no notification when the ATT status changes, so this module learns about it
// from two sources:
//   - whoever asked the user: every `requestTrackingAuthorization` completion, in
//     GMSingular or in the app, calls `reportATTStatus`;
//   - a re-read of the system value each time the app becomes active, which also catches
//     a change made in the iOS Settings app.
// Any number of observers can listen (the participant coordinator, GMSingular, a
// screen); each registration is independent and cancelled through its own token.

#if canImport(AppTrackingTransparency)
extension GMPrivacy {
    /// Receives the new status whenever the ATT answer changes.
    public typealias ATTStatusHandler = @Sendable (_ status: ATTrackingManager.AuthorizationStatus) -> Void

    /// The current ATT status, as the system reports it.
    public static var attStatus: ATTrackingManager.AuthorizationStatus {
        TrackingMonitor.shared.currentStatus()
    }

    /// `true` once the user answered the prompt, or iOS answered for them
    /// ("Allow Apps to Request to Track" off makes the status `.denied` without a prompt).
    public static var isATTResolved: Bool {
        attStatus != .notDetermined
    }

    /// Runs `handler` on every change of the ATT status, synchronously on the thread that
    /// reported it. Nothing is replayed at registration: check `isATTResolved` first.
    /// Keep the returned token to `cancel()` later.
    @discardableResult
    public static func observeATTStatus(_ handler: @escaping ATTStatusHandler) -> Observation {
        TrackingMonitor.shared.add(handler)
    }

    /// Call this from every `ATTrackingManager.requestTrackingAuthorization` completion.
    /// Observers run only when the status differs from the last known one.
    public static func reportATTStatus(_ status: ATTrackingManager.AuthorizationStatus) {
        TrackingMonitor.shared.update(to: status)
    }

    /// Re-reads the system value and notifies observers if it changed.
    /// Runs on its own on `UIApplication.didBecomeActiveNotification`.
    public static func refreshATTStatus() {
        TrackingMonitor.shared.refresh()
    }

    /// Test support: drops every tracking observer and replaces the system reader.
    static func resetATTForTests(reader: @escaping TrackingMonitor.StatusReader) {
        TrackingMonitor.shared.reset(reader: reader)
    }
}

/// Keeps the last known ATT status and the registered observers.
final class TrackingMonitor {
    typealias StatusReader = @Sendable () -> ATTrackingManager.AuthorizationStatus

    static let shared = TrackingMonitor()

    static let systemReader: StatusReader = { ATTrackingManager.trackingAuthorizationStatus }

    private let lock = NSLock()
    private var observers: [UUID: GMPrivacy.ATTStatusHandler] = [:]
    private var lastKnownStatus: ATTrackingManager.AuthorizationStatus
    private var statusReader: StatusReader
    private var activationObserver: NSObjectProtocol?

    private init() {
        statusReader = Self.systemReader
        lastKnownStatus = Self.systemReader()
        subscribeToActivation()
    }

    func currentStatus() -> ATTrackingManager.AuthorizationStatus {
        lock.lock()
        let reader = statusReader
        lock.unlock()
        return reader()
    }

    func add(_ handler: @escaping GMPrivacy.ATTStatusHandler) -> GMPrivacy.Observation {
        let id = UUID()
        lock.lock()
        observers[id] = handler
        lock.unlock()
        return GMPrivacy.Observation { [weak self] in
            self?.remove(id)
        }
    }

    func update(to status: ATTrackingManager.AuthorizationStatus) {
        lock.lock()
        guard status != lastKnownStatus else {
            lock.unlock()
            return
        }
        lastKnownStatus = status
        let handlers = Array(observers.values)
        lock.unlock()
        PrivacyLog.write("ATT", "status = \(status.logName)")
        handlers.forEach { $0(status) }
    }

    func refresh() {
        update(to: currentStatus())
    }

    func reset(reader: @escaping StatusReader) {
        lock.lock()
        observers.removeAll()
        statusReader = reader
        lastKnownStatus = reader()
        lock.unlock()
    }

    private func remove(_ id: UUID) {
        lock.lock()
        observers[id] = nil
        lock.unlock()
    }

    private func subscribeToActivation() {
        #if canImport(UIKit)
        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.refresh()
        }
        #endif
    }
}
#endif
