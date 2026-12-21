import Foundation

public struct BotsiProfile: Equatable, Sendable {
    public let appUserId: String
    public let country: String
    public let device: BotsiDevice

    /// - Parameters:
    ///   - appUserId: Botsi stores it once and never changes it.
    ///   - country: ISO 3166-1 alpha-2, or uppercase alpha-3.
    public init(appUserId: String, country: String, device: BotsiDevice = .current) {
        self.appUserId = appUserId
        self.country = country
        self.device = device
    }
}

public struct BotsiOffer: Codable, Equatable, Sendable {
    public let externalId: String
    public let paywallSessionId: String
    /// App Store product IDs, to check that the paywall on screen is the one Botsi chose.
    public let productIds: [String]

    public init(externalId: String, paywallSessionId: String, productIds: [String]) {
        self.externalId = externalId
        self.paywallSessionId = paywallSessionId
        self.productIds = productIds
    }
}

public enum GMBotsiError: LocalizedError, Equatable {
    case missingProfile
    case missingExternalId
    case invalidResponse
    case server(status: Int, code: String?, message: String?)

    public var errorDescription: String? {
        switch self {
        case .missingProfile:
            "Call createProfile before any other Botsi call."
        case .missingExternalId:
            "The Botsi paywall has no external ID."
        case .invalidResponse:
            "Could not read the Botsi response."
        case .server(let status, let code, let message):
            "Botsi returned \(status) \(code ?? ""): \(message ?? "")"
        }
    }
}
