import Foundation
import os

#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif

extension GMPrivacy {
    /// Writes `[GMPrivacy] [tag] message` to the log. Adapters written in the app use it
    /// so everything privacy-related shows under one filter. States only, never personal data.
    public static func log(_ tag: String, _ message: String) {
        PrivacyLog.write(tag, message)
    }
}

/// Every line is `[GMPrivacy] [tag] message`: filter the Xcode console by `[GMPrivacy]`.
/// Also in Console.app and `log stream --predicate 'subsystem == "gm.privacy"'`.
enum PrivacyLog {
    private static let logger = Logger(subsystem: "gm.privacy", category: "GMPrivacy")

    /// Test support: receives every line in addition to the system log.
    nonisolated(unsafe) static var sink: ((String) -> Void)?

    static func write(_ tag: String, _ message: String) {
        let line = "[GMPrivacy] [\(tag)] \(message)"
        logger.notice("\(line, privacy: .public)")
        sink?(line)
    }
}

#if canImport(AppTrackingTransparency)
extension ATTrackingManager.AuthorizationStatus {
    var logName: String {
        switch self {
        case .notDetermined: return "notDetermined"
        case .restricted: return "restricted"
        case .denied: return "denied"
        case .authorized: return "authorized"
        @unknown default: return "unknown(\(rawValue))"
        }
    }
}

extension PrivacyChoices {
    var logDescription: String {
        "doNotSell: \(doNotSell), att: \(attStatus.logName)"
    }
}
#endif
