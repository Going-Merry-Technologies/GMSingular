import Foundation

#if canImport(AppTrackingTransparency)
import AppTrackingTransparency

/// A snapshot of the two inputs every participant depends on: the user's "Do Not Sell or
/// Share" choice and the ATT answer. Participants receive one at registration and on
/// every change (see `PrivacyParticipant`).
public struct PrivacyChoices: Equatable, Sendable {
    /// The user asked not to sell or share their personal information.
    public let doNotSell: Bool

    /// The ATT answer, as the system reports it.
    public let attStatus: ATTrackingManager.AuthorizationStatus

    public init(doNotSell: Bool, attStatus: ATTrackingManager.AuthorizationStatus) {
        self.doNotSell = doNotSell
        self.attStatus = attStatus
    }

    /// The values right now, read from `GMPrivacy`.
    public static var current: PrivacyChoices {
        PrivacyChoices(doNotSell: GMPrivacy.doNotSell, attStatus: GMPrivacy.attStatus)
    }

    /// The user answered the ATT prompt, or iOS answered for them.
    public var isATTResolved: Bool {
        attStatus != .notDetermined
    }

    /// Advertising SDKs (Meta, ad networks) may start: the ATT answer is known, whatever
    /// it is, and the switch is off.
    public var allowsAdvertisingSDKs: Bool {
        isATTResolved && !doNotSell
    }

    /// Personalized ads and partner sharing are allowed: the switch is off and tracking
    /// was authorized.
    public var allowsPersonalizedAds: Bool {
        !doNotSell && attStatus == .authorized
    }
}
#endif
