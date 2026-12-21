import Foundation
import os

public actor GMBotsiClient {
    private enum Constants {
        static let baseURL = URL(string: "https://api.botsi.com")!
        static let retryDelays: [Duration] = [.seconds(1), .seconds(3), .seconds(9)]
        static let tooManyRequests = 429
        static let serverErrors = 500..<600
    }

    private static let logger = Logger(subsystem: "gm.botsi", category: "GMBotsi")

    private let publicKey: String
    private let placementId: String
    private let api: BotsiAPI
    private let store: BotsiProfileStoring
    private let retryDelays: [Duration]

    private var profile: BotsiProfile?
    private var profileTask: (appUserId: String, task: Task<String, Error>)?
    private var pendingAttributes: [String: String] = [:]
    private var attributesTask: Task<Void, Error>?

    /// - Parameter publicKey: the public key only. The secret key must never ship in an app.
    public init(publicKey: String, placementId: String) {
        self.init(
            publicKey: publicKey,
            placementId: placementId,
            transport: URLSession.shared,
            store: UserDefaultsBotsiProfileStore(defaults: .standard),
            retryDelays: Constants.retryDelays
        )
    }

    init(
        publicKey: String,
        placementId: String,
        transport: BotsiTransport,
        store: BotsiProfileStoring,
        retryDelays: [Duration]
    ) {
        self.publicKey = publicKey
        self.placementId = placementId
        self.api = BotsiAPI(baseURL: Constants.baseURL, publicKey: publicKey, transport: transport)
        self.store = store
        self.retryDelays = retryDelays
    }

    /// Call on every launch. Only the first call for a user reaches Botsi; the profile ID is stored.
    @discardableResult
    public func createProfile(_ profile: BotsiProfile) async throws -> String {
        self.profile = profile
        return try await resolveProfileId()
    }

    /// Attributes that fail to send are kept and sent again by the next call.
    public func setAttributes(_ attributes: [String: String]) async throws {
        let filled = attributes.filter { !$0.value.isEmpty }
        pendingAttributes.merge(filled) { _, new in new }
        try await sendPendingAttributes()
    }

    /// Waits for the attributes first, so Botsi decides with them. Never retries: on error, show
    /// the current paywall.
    public func fetchOffer() async throws -> BotsiOffer {
        let profileId = try await resolveProfileId()

        do {
            try await sendPendingAttributes()
        } catch {
            Self.logger.error("Offer requested without the pending attributes: \(error.localizedDescription, privacy: .public)")
        }

        return try await api.fetchPaywall(profileId: profileId, placementId: placementId)
    }

    /// Call once per paywall appearance. Botsi counts every call as a new view.
    public func reportPaywallShown(_ offer: BotsiOffer) async throws {
        var delays = retryDelays.makeIterator()

        while true {
            do {
                try await api.sendPaywallShown(sessionId: offer.paywallSessionId)
                return
            } catch let error as GMBotsiError {
                guard Self.canRetry(error), let delay = delays.next() else {
                    throw error
                }

                try await Task.sleep(for: delay)
            }
        }
    }

    private func resolveProfileId() async throws -> String {
        guard let profile else {
            throw GMBotsiError.missingProfile
        }

        if let stored = store.load(), stored.publicKey == publicKey, stored.appUserId == profile.appUserId {
            return stored.profileId
        }

        if let profileTask, profileTask.appUserId == profile.appUserId {
            return try await profileTask.task.value
        }

        let task = Task { [api] in
            try await api.createProfile(profile)
        }
        profileTask = (profile.appUserId, task)

        defer {
            if profileTask?.appUserId == profile.appUserId {
                profileTask = nil
            }
        }

        let profileId = try await task.value
        store.save(StoredBotsiProfile(publicKey: publicKey, appUserId: profile.appUserId, profileId: profileId))
        return profileId
    }

    private func sendPendingAttributes() async throws {
        let previous = attributesTask
        let task = Task { [weak self] in
            _ = await previous?.result
            try await self?.postPendingAttributes()
        }
        attributesTask = task
        try await task.value
    }

    private func postPendingAttributes() async throws {
        let batch = pendingAttributes

        guard !batch.isEmpty else {
            return
        }

        try await api.addAttributes(batch, profileId: try await resolveProfileId())
        pendingAttributes = pendingAttributes.filter { batch[$0.key] != $0.value }
    }

    private static func canRetry(_ error: GMBotsiError) -> Bool {
        guard case .server(let status, _, _) = error else {
            return false
        }

        return status == Constants.tooManyRequests || Constants.serverErrors.contains(status)
    }
}
