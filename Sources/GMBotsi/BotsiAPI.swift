import Foundation

protocol BotsiTransport {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: BotsiTransport {}

struct BotsiAPI {
    private enum Constants {
        static let requestTimeout: TimeInterval = 10
        static let successCodes = 200..<300
    }

    let baseURL: URL
    let publicKey: String
    let transport: BotsiTransport

    func createProfile(_ profile: BotsiProfile) async throws -> String {
        let body = CreateProfileBody(
            country: profile.country,
            device: profile.device.model,
            os: profile.device.os,
            platform: profile.device.platform,
            appVersion: profile.device.appVersion,
            appUserId: profile.appUserId,
            locale: profile.device.locale,
            appBuild: profile.device.appBuild
        )
        let created: ProfileData = try decode(await post("v2/profiles", body: body))
        return created.profileId
    }

    func addAttributes(_ attributes: [String: String], profileId: String) async throws {
        let custom = attributes
            .sorted { $0.key < $1.key }
            .map { AttributesBody.Attribute(key: $0.key, value: $0.value) }
        try await post("v2/custom-attributes", body: AttributesBody(profileId: profileId, custom: custom))
    }

    func fetchPaywall(profileId: String, placementId: String) async throws -> BotsiOffer {
        let body = PaywallBody(profileId: profileId, placementId: placementId)
        let paywall: PaywallData = try decode(await post("v2/paywall", body: body))

        guard let externalId = paywall.externalId, !externalId.isEmpty else {
            throw GMBotsiError.missingExternalId
        }

        return BotsiOffer(
            externalId: externalId,
            paywallSessionId: paywall.paywallSessionId,
            productIds: paywall.paywallProducts?.compactMap { $0.appStore?.productId } ?? []
        )
    }

    func sendPaywallShown(sessionId: String) async throws {
        try await post("v2/events", body: PaywallShownBody(paywallSessionId: sessionId))
    }

    @discardableResult
    private func post(_ path: String, body: some Encodable) async throws -> Data {
        var request = URLRequest(
            url: baseURL.appendingPathComponent(path),
            timeoutInterval: Constants.requestTimeout
        )
        request.httpMethod = "POST"
        request.setValue(publicKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await transport.data(for: request)

        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw GMBotsiError.invalidResponse
        }

        guard Constants.successCodes.contains(status) else {
            let failure = try? JSONDecoder().decode(FailureBody.self, from: data)
            throw GMBotsiError.server(status: status, code: failure?.code, message: failure?.error)
        }

        return data
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        guard let envelope = try? JSONDecoder().decode(Envelope<Value>.self, from: data) else {
            throw GMBotsiError.invalidResponse
        }

        return envelope.data
    }
}

private struct CreateProfileBody: Encodable {
    let country: String
    let device: String
    let os: String
    let platform: String
    let appVersion: String
    let appUserId: String
    let locale: String?
    let appBuild: String?
}

private struct AttributesBody: Encodable {
    struct Attribute: Encodable {
        let key: String
        let value: String
    }

    let profileId: String
    let custom: [Attribute]
}

private struct PaywallBody: Encodable {
    let profileId: String
    let placementId: String
}

private struct PaywallShownBody: Encodable {
    let eventType = "paywall_shown"
    let paywallSessionId: String
}

private struct Envelope<Value: Decodable>: Decodable {
    let data: Value
}

private struct ProfileData: Decodable {
    let profileId: String
}

private struct PaywallData: Decodable {
    struct Product: Decodable {
        struct AppStore: Decodable {
            let productId: String
        }

        let appStore: AppStore?
    }

    let externalId: String?
    let paywallSessionId: String
    let paywallProducts: [Product]?
}

private struct FailureBody: Decodable {
    let error: String?
    let code: String?
}
