import Foundation

#if canImport(AppTrackingTransparency)

/// Anything that must honor the user's privacy choices: an SDK adapter, an analytics
/// user property, a feature flag. Register it once with `GMPrivacy.register`; it receives
/// the current choices at registration and on every change, on the main thread.
@MainActor
public protocol PrivacyParticipant: AnyObject {
    /// Listed by `GMPrivacy.participantNames`, for logs and audits.
    var participantName: String { get }

    /// Pushes `choices` to whatever this participant controls. Called at registration and
    /// on every change, so it must be safe to call repeatedly with the same values.
    func apply(_ choices: PrivacyChoices)
}

extension PrivacyParticipant {
    public var participantName: String {
        String(describing: type(of: self))
    }
}

/// An SDK that starts once, when the ATT answer is known and the switch is off, and that
/// can only be restricted, not stopped, once it runs. Meta is the model case.
/// Conformers implement `isStarted`, `start()` and `restrict()`; `apply` is provided.
@MainActor
public protocol PrivacyGatedSDK: PrivacyParticipant {
    /// `true` once `start()` ran in this session.
    var isStarted: Bool { get }

    /// Starts the SDK. Called once per session, with the ATT answer known and the switch off.
    func start()

    /// Stops data from leaving for the rest of the session. Called when the switch turns
    /// on while the SDK runs, and again on later changes: must be idempotent.
    func restrict()
}

extension PrivacyGatedSDK {
    public func apply(_ choices: PrivacyChoices) {
        switch PrivacyGate.action(for: choices, isStarted: isStarted) {
        case .start:
            PrivacyLog.write(participantName, "start")
            start()
        case .restrict:
            PrivacyLog.write(participantName, "restrict")
            restrict()
        case .nothing:
            break
        }
    }
}

/// The decision shared by every gated SDK, kept pure so it is tested without an SDK.
public enum PrivacyGate {
    public enum Action: Equatable, Sendable {
        case start
        case restrict
        case nothing
    }

    /// Before the SDK starts: start only when the ATT answer is known and the switch is
    /// off. Once started: restrict when the switch is on. Turning the switch back off
    /// takes effect on the next launch, when the SDK starts with its default settings.
    public static func action(for choices: PrivacyChoices, isStarted: Bool) -> Action {
        if isStarted {
            return choices.doNotSell ? .restrict : .nothing
        }
        return choices.allowsAdvertisingSDKs ? .start : .nothing
    }
}

/// A participant made of a closure, for one-line cases such as an analytics user property.
final class ClosureParticipant: PrivacyParticipant {
    let participantName: String
    private let body: (PrivacyChoices) -> Void

    init(name: String, body: @escaping (PrivacyChoices) -> Void) {
        participantName = name
        self.body = body
    }

    func apply(_ choices: PrivacyChoices) {
        body(choices)
    }
}
#endif
