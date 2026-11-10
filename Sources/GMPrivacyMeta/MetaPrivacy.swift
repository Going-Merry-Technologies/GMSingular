import FacebookCore
import Foundation
import GMPrivacy

/// The Meta SDK as a privacy participant; replaces the `ApplicationDelegate` call at launch.
/// Use it through `GMPrivacy.meta` and `GMPrivacy.register(.meta)`.
/// Starts the SDK once, when the ATT answer is known (any answer) and the switch is off.
/// If the switch turns on while the SDK runs, mutes it for the rest of the session: the
/// SDK has no stop API, so automatic events and IDFA collection go off, the event queue
/// is frozen and Limited Data Use is set. Requires `FacebookAutoInitEnabled = false` in
/// the app's Info.plist.
public final class MetaPrivacy: PrivacyGatedSDK {
    /// Where Meta's Limited Data Use flag says the user is.
    public enum LimitedDataUseRegion: Sendable {
        /// United States / California, whatever the device's location: the user's explicit
        /// choice wins over geolocation. Default.
        case california
        /// Meta decides from the device's IP; a user outside California is processed normally.
        case deviceLocation

        var country: Int32 { self == .california ? 1 : 0 }
        var state: Int32 { self == .california ? 1000 : 0 }
    }

    private enum LimitedDataUse {
        static let options = ["LDU"]
    }

    public nonisolated static let shared = MetaPrivacy()

    /// Runs on the main thread right after the SDK starts: the place for the install event.
    public var onStart: (() -> Void)?

    /// Forced to California on purpose: the user's explicit choice wins over geolocation.
    public var limitedDataUseRegion: LimitedDataUseRegion = .california

    private let startFlag = StartFlag()

    private nonisolated init() {}

    /// `true` once the SDK was initialized in this session.
    public nonisolated var isStarted: Bool {
        startFlag.value
    }

    /// `true` while the app may log Meta events: the SDK runs and the switch is off.
    /// The SDK raises when used before it starts, so every manual call checks this.
    public nonisolated var canSendEvents: Bool {
        isStarted && !GMPrivacy.doNotSell
    }

    public func start() {
        startFlag.value = true
        ApplicationDelegate.shared.initializeSDK()
        AppEvents.shared.activateApp()
        onStart?()
    }

    public func restrict() {
        let settings = Settings.shared
        settings.isAutoLogAppEventsEnabled = false
        settings.isAdvertiserIDCollectionEnabled = false
        settings.setDataProcessingOptions(
            LimitedDataUse.options,
            country: limitedDataUseRegion.country,
            state: limitedDataUseRegion.state
        )
        AppEvents.shared.flushBehavior = .explicitOnly
    }
}

/// Lock-guarded flag, readable off the main actor by the event guards.
private final class StartFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

extension GMPrivacy {
    /// The Meta adapter: `GMPrivacy.meta.onStart`, `GMPrivacy.meta.canSendEvents`.
    public static var meta: MetaPrivacy { .shared }
}

extension PrivacyParticipant where Self == MetaPrivacy {
    /// `GMPrivacy.register(.meta)`
    public static var meta: MetaPrivacy { .shared }
}
