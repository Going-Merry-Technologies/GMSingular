import FirebaseAnalytics
import Foundation
import GMPrivacy

/// Firebase Analytics as a privacy participant; `GMPrivacy.register(.firebase)` after
/// `FirebaseApp.configure()`.
/// Sets Google's CCPA signal, the `allow_personalized_ads` user property: `true` only with
/// the switch off and ATT authorized.
public final class FirebasePrivacy: PrivacyParticipant {
    private enum UserProperty {
        static let allowPersonalizedAds = "allow_personalized_ads"
    }

    public nonisolated static let shared = FirebasePrivacy()

    private nonisolated init() {}

    public func apply(_ choices: PrivacyChoices) {
        let value = choices.allowsPersonalizedAds ? "true" : "false"
        GMPrivacy.log("Firebase", "\(UserProperty.allowPersonalizedAds) = \(value)")
        Analytics.setUserProperty(value, forName: UserProperty.allowPersonalizedAds)
    }
}

extension GMPrivacy {
    /// The Firebase adapter.
    public static var firebase: FirebasePrivacy { .shared }
}

extension PrivacyParticipant where Self == FirebasePrivacy {
    /// `GMPrivacy.register(.firebase)`
    public static var firebase: FirebasePrivacy { .shared }
}
