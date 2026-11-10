import Foundation
import GMPrivacy
import SimpleKeychain
import Singular

#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif

#if canImport(Singular)
import Singular
#else
// Stub to allow building where the Singular binary SDK is unavailable (e.g., macOS SwiftPM).
enum Singular {
    static func singularID() -> String? { nil }
    static func setCustomUserId(_ id: String) {}
    static func limitDataSharing(_ shouldLimit: Bool) {}
}
#endif

public struct CreateAppUserRequest: Codable, Equatable {
    public let customUserId: String?
    public let adaptyId: String?
    public let deviceId: String
    public let singularDeviceId: String
    public let appStoreCountry: String?
    public let appVersion: String?
    public let iosVersion: String?

    public init(
        customUserId: String? = nil,
        adaptyId: String? = nil,
        deviceId: String,
        singularDeviceId: String,
        appStoreCountry: String? = nil,
        appVersion: String? = nil,
        iosVersion: String? = nil
    ) {
        self.customUserId = customUserId
        self.adaptyId = adaptyId
        self.deviceId = deviceId
        self.singularDeviceId = singularDeviceId
        self.appStoreCountry = appStoreCountry
        self.appVersion = appVersion
        self.iosVersion = iosVersion
    }

    enum CodingKeys: String, CodingKey {
        case customUserId = "custom_user_id"
        case adaptyId = "adapty_id"
        case deviceId = "device_id"
        case singularDeviceId = "singular_device_id"
        case appStoreCountry = "app_store_country"
        case appVersion = "app_version"
        case iosVersion = "iOS_version"
    }
}

public struct AppUserResponse: Codable, Equatable {
    public let applicationId: String
    public let customUserId: String
    public let adaptyId: String?
    public let deviceId: String
    public let singularDeviceId: String
    public let appStoreCountry: String?
    public let appVersion: String?
    public let iosVersion: String?

    public init(
        applicationId: String,
        customUserId: String,
        adaptyId: String? = nil,
        deviceId: String,
        singularDeviceId: String,
        appStoreCountry: String? = nil,
        appVersion: String? = nil,
        iosVersion: String? = nil
    ) {
        self.applicationId = applicationId
        self.customUserId = customUserId
        self.adaptyId = adaptyId
        self.deviceId = deviceId
        self.singularDeviceId = singularDeviceId
        self.appStoreCountry = appStoreCountry
        self.appVersion = appVersion
        self.iosVersion = iosVersion
    }

    enum CodingKeys: String, CodingKey {
        case applicationId = "application_id"
        case customUserId = "custom_user_id"
        case adaptyId = "adapty_id"
        case deviceId = "device_id"
        case singularDeviceId = "singular_device_id"
        case appStoreCountry = "app_store_country"
        case appVersion = "app_version"
        case iosVersion = "iOS_version"
    }
}

public enum GMSingularError: LocalizedError {
    case missingRequestData
    case missingSingularDeviceId
    case missingSingularConfiguration
    case invalidStatusCode(Int)
    case encodingFailed
    case decodingFailed
    case keychain(Error)

    public var errorDescription: String? {
        switch self {
        case .missingRequestData:
            "Missing app user request payload."
        case .missingSingularDeviceId:
            "A singular_device_id is required but was not provided or discoverable."
        case .missingSingularConfiguration:
            "Singular configuration could not be found. Call startSingularSession first."
        case .invalidStatusCode(let statusCode):
            "Unexpected status code: \(statusCode)"
        case .encodingFailed:
            "Could not encode the app user payload for the request."
        case .decodingFailed:
            "Could not decode the server response."
        case .keychain(let error):
            "Keychain failure: \(error.localizedDescription)"
        }
    }
}

public enum TrackingAuthorizationStatus: Equatable {
    case notDetermined
    case restricted
    case denied
    case authorized
    case unavailable
}

#if canImport(AppTrackingTransparency)
@available(iOS 14, *)
extension TrackingAuthorizationStatus {
    init(from status: ATTrackingManager.AuthorizationStatus) {
        switch status {
        case .authorized:
            self = .authorized
        case .denied:
            self = .denied
        case .restricted:
            self = .restricted
        case .notDetermined:
            self = .notDetermined
        @unknown default:
            self = .unavailable
        }
    }
}
#endif

public protocol NetworkClient {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: NetworkClient {}

public protocol KeychainStoring {
    func string(forKey key: String) throws -> String?
    func set(_ string: String, forKey key: String) throws
    func deleteItem(forKey key: String) throws
}

struct SimpleKeychainStore: KeychainStoring {
    private let keychain: SimpleKeychain

    init(service: String) {
        self.keychain = SimpleKeychain(service: service)
    }

    func string(forKey key: String) throws -> String? {
        do {
            return try keychain.string(forKey: key)
        } catch SimpleKeychainError.itemNotFound {
            return nil
        } catch {
            throw error
        }
    }

    func set(_ string: String, forKey key: String) throws {
        try keychain.set(string, forKey: key)
    }

    func deleteItem(forKey key: String) throws {
        try keychain.deleteItem(forKey: key)
    }
}

public protocol SingularUserSetting {
    func setCustomUserId(_ id: String)

    /// Singular's CCPA opt-out. When `true`, the user's data is not shared with partners.
    func limitDataSharing(_ shouldLimit: Bool)
}

public struct LiveSingularUserSetter: SingularUserSetting {
    public init() {}

    public func setCustomUserId(_ id: String) {
        Singular.setCustomUserId(id)
    }

    public func limitDataSharing(_ shouldLimit: Bool) {
        Singular.limitDataSharing(shouldLimit)
    }
}

public actor GMSingularClient {
    public static let shared = GMSingularClient()

    private let baseURL: URL
    private let requestPath: String
    private let keychainKey = "gm.singular.app_user"
    private let store: KeychainStoring
    private let network: NetworkClient
    let singularUserSetter: SingularUserSetting
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var cachedAppUser: AppUserResponse?
    private var pendingSingularConfig: SingularConfig?
    var privacyObservation: GMPrivacy.Observation?
    var trackingObservation: GMPrivacy.Observation?

    public init(
        baseURL: URL = URL(string: "https://events.goingmerry.xyz")!,
        requestPath: String = "v1/app-users",
        keychainService: String = "com.goingmerry.gmsingular",
        network: NetworkClient = URLSession.shared,
        singularUserSetter: SingularUserSetting = LiveSingularUserSetter(),
        keychainStore: KeychainStoring? = nil
    ) {
        self.baseURL = baseURL
        self.requestPath = requestPath
        self.store = keychainStore ?? SimpleKeychainStore(service: keychainService)
        self.network = network
        self.singularUserSetter = singularUserSetter
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
    }

    /// Registers or fetches the app user from the Going Merry backend.
    /// - Parameters:
    ///   - customUserId: your app's user identifier, the same value passed to Singular and
    ///     to Adapty as `customerUserId`.
    ///   - adaptyId: the Adapty **profile ID** (`AdaptyProfile.profileId`), not the customer
    ///     user ID. The backend matches it against `profile_id` in Adapty's webhooks.
    @discardableResult
    public func initialize(
        applicationId: String,
        customUserId: String? = nil,
        adaptyId: String? = nil,
        deviceId: String,
        singularDeviceId: String? = nil,
        appStoreCountry: String? = nil,
        appVersion: String? = nil,
        iosVersion: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> AppUserResponse {
        if !forceRefresh, let stored = try await loadStoredAppUser() {
            applySingularCustomUserId(stored.customUserId)
            return stored
        }

        let resolvedSingularDeviceId = try resolveSingularDeviceId(
            singularDeviceId,
            cachedValue: cachedAppUser?.singularDeviceId
        )

        let request = CreateAppUserRequest(
            customUserId: customUserId,
            adaptyId: adaptyId,
            deviceId: deviceId,
            singularDeviceId: resolvedSingularDeviceId,
            appStoreCountry: appStoreCountry,
            appVersion: appVersion,
            iosVersion: iosVersion ?? Self.currentOSVersion()
        )

        let appUser = try await createAppUser(applicationId: applicationId, request: request)
        try persist(appUser: appUser)
        cachedAppUser = appUser
        applySingularCustomUserId(appUser.customUserId)
        return appUser
    }

    public func currentAppUser() async throws -> AppUserResponse? {
        if let cachedAppUser {
            return cachedAppUser
        }

        let stored = try await loadStoredAppUser()
        return stored
    }

    public func clearStoredAppUser() async throws {
        cachedAppUser = nil
        do {
            try store.deleteItem(forKey: keychainKey)
        } catch {
            throw GMSingularError.keychain(error)
        }
    }

    public func savedCustomUserId() async throws -> String? {
        try await currentAppUser()?.customUserId
    }

    public func savedSingularDeviceId() async throws -> String? {
        try await currentAppUser()?.singularDeviceId
    }

    public func savedAdaptyId() async throws -> String? {
        try await currentAppUser()?.adaptyId
    }

    @discardableResult
    public func startSingularSession(
        singularApiKey: String,
        singularSecret: String,
        userActivity: NSUserActivity?,
        customerUserId: String?,
        enableLogging: Bool = true,
        clipboardAttribution: Bool = true,
        brandedDomains: [String]? = nil,
        singularLinksHandler: ((SingularLinkParams?) -> Void)? = nil,
        deviceAttributionCallback: (([AnyHashable: Any]?) -> Void)? = nil
    ) -> Bool {
        guard let config = makeSingularConfig(
            singularApiKey: singularApiKey,
            singularSecret: singularSecret,
            userActivity: userActivity,
            customerUserId: customerUserId,
            enableLogging: enableLogging,
            clipboardAttribution: clipboardAttribution,
            brandedDomains: brandedDomains,
            singularLinksHandler: singularLinksHandler,
            deviceAttributionCallback: deviceAttributionCallback
        ) else {
            pendingSingularConfig = nil
            return false
        }

        pendingSingularConfig = config
        return true
    }

    public func makeSingularConfig(
        singularApiKey: String,
        singularSecret: String,
        userActivity: NSUserActivity?,
        customerUserId: String?,
        enableLogging: Bool = true,
        clipboardAttribution: Bool = true,
        brandedDomains: [String]? = nil,
        singularLinksHandler: ((SingularLinkParams?) -> Void)? = nil,
        deviceAttributionCallback: (([AnyHashable: Any]?) -> Void)? = nil
    ) -> SingularConfig? {
        let trimmedKey = singularApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = singularSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedKey.isEmpty,
              !trimmedSecret.isEmpty,
              let config = SingularConfig(apiKey: trimmedKey, andSecret: trimmedSecret) else {
            return nil
        }

        config.userActivity = userActivity
        config.waitForTrackingAuthorizationWithTimeoutInterval = 300
        config.skAdNetworkEnabled = true

        // Enable ODM (Organic Data Management) / ICM (Install Claiming Module)
        // This enables clipboard attribution for Google Ads campaigns
        config.clipboardAttribution = clipboardAttribution

        // Branded link domains (e.g. "<brand>.sng.link") so Singular can resolve
        // universal links opened on already-installed devices.
        if let brandedDomains, !brandedDomains.isEmpty {
            config.brandedDomains = brandedDomains
        }

        // Deep link / deferred deep link callback. Fires on Singular.start with the
        // resolved link params (passthrough, deep link, url params), including the
        // deferred deep link for fresh installs. Callers use this to receive web-to-app
        // attribution payloads (e.g. a FunnelFox ffkey delivered via _p).
        if let singularLinksHandler {
            config.singularLinksHandler = singularLinksHandler
        }

        // Device attribution callback — delivers the attribution payload so callers can
        // forward it to other systems (e.g. Adapty.updateAttribution).
        if let deviceAttributionCallback {
            config.deviceAttributionCallback = deviceAttributionCallback
        }

        config.conversionValuesUpdatedCallback = { conversionValue, coarse, locked in
            #if DEBUG
            print("[Singular] Conversion value updated:", conversionValue?.stringValue ?? "nil", coarse ?? "nil", locked)
            #endif
        }

        if let id = customerUserId ?? cachedAppUser?.customUserId {
            applySingularCustomUserId(id)
        }

        return config
    }

    @discardableResult
    public func requestTrackingAuthorizationAndStartSingularSession(
        using config: SingularConfig? = nil
    ) async throws -> TrackingAuthorizationStatus {
        let configToStart = try resolvedSingularConfig(using: config)

        #if canImport(AppTrackingTransparency)
        if #available(iOS 14, *) {
            let status = await withCheckedContinuation { continuation in
                ATTrackingManager.requestTrackingAuthorization { status in
                    GMPrivacy.reportATTStatus(status)
                    continuation.resume(returning: TrackingAuthorizationStatus(from: status))
                }
            }

            // Must precede `Singular.start` so the install event already carries the decision.
            applyDataSharing(trackingStatus: status)
            observePrivacyChangesIfNeeded()
            startSingular(with: configToStart)
            await waitForSingularID()
            return status
        }
        #endif

        applyDataSharing(trackingStatus: .unavailable)
        observePrivacyChangesIfNeeded()
        startSingular(with: configToStart)
        await waitForSingularID()
        return .unavailable
    }
    
    @discardableResult
    func waitForSingularID(timeout: TimeInterval = 3.0) async -> String? {
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if let id = Singular.singularID(), !id.isEmpty {
                return id
            }

            try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        }

        return nil
    }

    private func createAppUser(applicationId: String, request: CreateAppUserRequest) async throws -> AppUserResponse {
        let url = baseURL.appendingPathComponent(requestPath)
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let trimmedAppId = applicationId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAppId.isEmpty else { throw GMSingularError.missingRequestData }
        urlRequest.setValue("Bearer \(trimmedAppId)", forHTTPHeaderField: "Authorization")

        do {
            urlRequest.httpBody = try encoder.encode(request)
        } catch {
            throw GMSingularError.encodingFailed
        }

        let (data, response) = try await network.data(for: urlRequest)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1

        print("[createAppUser] Data: ", String(data: data, encoding: .utf8) ?? "")

        guard (200..<300).contains(statusCode) else {
            throw GMSingularError.invalidStatusCode(statusCode)
        }

        do {
            return try decoder.decode(AppUserResponse.self, from: data)
        } catch {
            throw GMSingularError.decodingFailed
        }
    }

    private func persist(appUser: AppUserResponse) throws {
        guard let encoded = try? encoder.encode(appUser),
              let jsonString = String(data: encoded, encoding: .utf8) else {
            throw GMSingularError.encodingFailed
        }

        do {
            try store.set(jsonString, forKey: keychainKey)
        } catch {
            throw GMSingularError.keychain(error)
        }
    }

    private func loadStoredAppUser() async throws -> AppUserResponse? {
        if let cachedAppUser {
            return cachedAppUser
        }

        let storedString: String
        do {
            guard let value = try store.string(forKey: keychainKey) else { return nil }
            storedString = value
        } catch {
            throw GMSingularError.keychain(error)
        }

        guard let data = storedString.data(using: .utf8) else {
            throw GMSingularError.decodingFailed
        }

        do {
            let decoded = try decoder.decode(AppUserResponse.self, from: data)
            cachedAppUser = decoded
            return decoded
        } catch {
            throw GMSingularError.decodingFailed
        }
    }

    private func resolveSingularDeviceId(_ provided: String?, cachedValue: String?) throws -> String {
        if let resolved = provided?.trimmingCharacters(in: .whitespacesAndNewlines), !resolved.isEmpty {
            return resolved
        }

        if let cached = cachedValue?.trimmingCharacters(in: .whitespacesAndNewlines), !cached.isEmpty {
            return cached
        }

        if let sdkValue = Singular.singularID(), !sdkValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return sdkValue
        }

        throw GMSingularError.missingSingularDeviceId
    }

    private func applySingularCustomUserId(_ customUserId: String) {
        let trimmed = customUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        singularUserSetter.setCustomUserId(trimmed)
    }

    private static func currentOSVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private func resolvedSingularConfig(using config: SingularConfig?) throws -> SingularConfig {
        if let config {
            pendingSingularConfig = config
            return config
        }

        if let pendingSingularConfig {
            return pendingSingularConfig
        }

        throw GMSingularError.missingSingularConfiguration
    }

    private func startSingular(with config: SingularConfig) {
        Singular.start(config)
        Singular.event("app_open")
        pendingSingularConfig = nil
    }
}
