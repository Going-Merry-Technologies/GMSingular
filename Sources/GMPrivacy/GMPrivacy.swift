import Foundation

/// The user's "Do Not Sell or Share My Personal Information" choice (CCPA opt-out).
/// Default `false`: California law is opt-out.
///
/// Owns the storage; apps read and write `doNotSell` only. SDKs receive the choice as
/// participants (`GMPrivacy.register`), together with the ATT answer (`GMPrivacy+Tracking.swift`).
public enum GMPrivacy {
    /// Receives the new value whenever `doNotSell` changes.
    public typealias ChangeHandler = @Sendable (_ doNotSell: Bool) -> Void

    /// A registered observer. It stays active until `cancel()` is called.
    public final class Observation {
        private let onCancel: () -> Void

        init(onCancel: @escaping () -> Void) {
            self.onCancel = onCancel
        }

        public func cancel() {
            onCancel()
        }
    }

    /// Storage key. Private to this module: apps read and write `doNotSell` only.
    static let storageKey = "gm.privacy.doNotSell"

    /// Overridable so tests run against an isolated suite.
    static var defaults: UserDefaults = .standard

    private static let lock = NSLock()
    private static var observers: [UUID: ChangeHandler] = [:]

    /// `true` when the user asked not to sell or share their personal information.
    /// Persisted across launches. Setting the same value again does not notify observers.
    public static var doNotSell: Bool {
        get { defaults.bool(forKey: storageKey) }
        set {
            let previous = defaults.bool(forKey: storageKey)
            defaults.set(newValue, forKey: storageKey)
            guard previous != newValue else { return }
            PrivacyLog.write("Switch", "doNotSell = \(newValue)")
            notifyObservers(newValue)
        }
    }

    /// Runs `handler` on every change of `doNotSell`, synchronously on the thread that
    /// changed the value. Keep the returned token to `cancel()` later.
    @discardableResult
    public static func observeDoNotSell(_ handler: @escaping ChangeHandler) -> Observation {
        let id = UUID()
        lock.lock()
        observers[id] = handler
        lock.unlock()
        return Observation { GMPrivacy.removeObserver(id) }
    }

    private static func removeObserver(_ id: UUID) {
        lock.lock()
        observers[id] = nil
        lock.unlock()
    }

    private static func notifyObservers(_ value: Bool) {
        lock.lock()
        let handlers = Array(observers.values)
        lock.unlock()
        handlers.forEach { $0(value) }
    }

    /// Test support: drops every observer.
    static func removeAllObservers() {
        lock.lock()
        observers.removeAll()
        lock.unlock()
    }
}
