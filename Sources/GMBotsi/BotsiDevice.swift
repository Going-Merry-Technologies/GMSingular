import Foundation

public struct BotsiDevice: Equatable, Sendable {
    public let model: String
    public let os: String
    public let platform: String
    public let appVersion: String
    public let appBuild: String?
    public let locale: String?

    public init(
        model: String,
        os: String,
        platform: String,
        appVersion: String,
        appBuild: String?,
        locale: String?
    ) {
        self.model = model
        self.os = os
        self.platform = platform
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.locale = locale
    }

    public static var current: BotsiDevice {
        let model = machineIdentifier()
        let isPad = model.hasPrefix("iPad")
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let info = Bundle.main.infoDictionary

        return BotsiDevice(
            model: model,
            os: "\(isPad ? "iPadOS" : "iOS") \(version.majorVersion).\(version.minorVersion)",
            platform: isPad ? "ipados" : "ios",
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "unknown",
            appBuild: info?["CFBundleVersion"] as? String,
            locale: localeCode(for: .current)
        )
    }

    static func localeCode(for locale: Locale) -> String? {
        guard let language = locale.language.languageCode?.identifier else {
            return nil
        }

        guard let region = locale.region?.identifier else {
            return language
        }

        return "\(language)_\(region)"
    }

    private static func machineIdentifier() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }

        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
