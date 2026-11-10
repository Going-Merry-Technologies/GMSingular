import Foundation

#if canImport(AppTrackingTransparency)
extension GMPrivacy {
    /// Registers `participant`, applies the current choices to it now and again on every
    /// change of the switch or the ATT answer, on the main thread. The coordinator keeps
    /// a strong reference until the returned token is cancelled; app-lifetime SDK
    /// adapters can ignore the token.
    @MainActor
    @discardableResult
    public static func register<P: PrivacyParticipant>(_ participant: P) -> Observation {
        PrivacyCoordinator.shared.register(participant)
    }

    /// A one-line participant, for example
    /// `GMPrivacy.register(name: "Firebase") { Analytics.setUserProperty(...) }`.
    @MainActor
    @discardableResult
    public static func register(
        name: String,
        apply: @escaping (PrivacyChoices) -> Void
    ) -> Observation {
        PrivacyCoordinator.shared.register(ClosureParticipant(name: name, body: apply))
    }

    /// Names of the registered participants, in registration order. For logs and the
    /// privacy audit ("which SDKs are gated in this build").
    @MainActor
    public static var participantNames: [String] {
        PrivacyCoordinator.shared.names
    }

    /// Test support: drops every participant and the coordinator's own subscriptions.
    @MainActor
    static func removeAllParticipants() {
        PrivacyCoordinator.shared.removeAll()
    }
}

/// Fans the two inputs out to the registered participants, in registration order.
@MainActor
final class PrivacyCoordinator {
    static let shared = PrivacyCoordinator()

    private var participants: [(id: UUID, participant: PrivacyParticipant)] = []
    private var sources: [GMPrivacy.Observation] = []

    private init() {}

    var names: [String] {
        participants.map { $0.participant.participantName }
    }

    func register(_ participant: PrivacyParticipant) -> GMPrivacy.Observation {
        let id = UUID()
        participants.append((id: id, participant: participant))
        subscribeIfNeeded()
        let choices = PrivacyChoices.current
        PrivacyLog.write("Coordinator", "register \(participant.participantName) (\(choices.logDescription))")
        participant.apply(choices)
        return GMPrivacy.Observation { [weak self] in
            Task { @MainActor [weak self] in
                self?.remove(id)
            }
        }
    }

    func removeAll() {
        participants.removeAll()
        sources.forEach { $0.cancel() }
        sources.removeAll()
    }

    private func remove(_ id: UUID) {
        participants.removeAll { $0.id == id }
    }

    /// Listens to both inputs once. Handlers run on the thread that changed the value,
    /// so they hop to the main actor; a change made on the main thread is applied at once.
    private func subscribeIfNeeded() {
        guard sources.isEmpty else { return }
        sources = [
            GMPrivacy.observeDoNotSell { [weak self] _ in
                Self.onMain { self?.applyToAll() }
            },
            GMPrivacy.observeATTStatus { [weak self] _ in
                Self.onMain { self?.applyToAll() }
            },
        ]
    }

    private func applyToAll() {
        let choices = PrivacyChoices.current
        PrivacyLog.write("Coordinator", "apply \(names.joined(separator: ", ")) (\(choices.logDescription))")
        participants.forEach { $0.participant.apply(choices) }
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            DispatchQueue.main.async { work() }
        }
    }
}
#endif
