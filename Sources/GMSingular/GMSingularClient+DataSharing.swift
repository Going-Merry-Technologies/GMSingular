import Foundation
import GMPrivacy

// MARK: - Limit Data Sharing (CCPA opt-out)
//
// Singular keeps attributing for us but forwards nothing to ad partners (Meta postbacks
// included) when the user opted out or did not authorize tracking. Applied right before
// `Singular.start` and again on every change of either input. Uses the low-level
// observers instead of `GMPrivacy.register` because the client is an actor and applies
// the decision itself.

extension GMSingularClient {
    /// Whether Singular must limit data sharing with partners for this user.
    /// Apps that call `Singular.start` themselves use this right before starting.
    public static func shouldLimitDataSharing(
        trackingStatus: TrackingAuthorizationStatus
    ) -> Bool {
        GMPrivacy.doNotSell || trackingStatus != .authorized
    }

    /// Pushes the current decision to the Singular SDK.
    func applyDataSharing(trackingStatus: TrackingAuthorizationStatus) {
        let limit = Self.shouldLimitDataSharing(trackingStatus: trackingStatus)
        GMPrivacy.log("Singular", "limitDataSharing = \(limit)")
        singularUserSetter.limitDataSharing(limit)
    }

    /// Re-applies the decision whenever the switch or the ATT answer changes while the
    /// app is open. Registers each observer once.
    func observePrivacyChangesIfNeeded() {
        if privacyObservation == nil {
            privacyObservation = GMPrivacy.observeDoNotSell { [weak self] _ in
                self?.reapplyDataSharing(trackingStatus: Self.currentTrackingStatus())
            }
        }

        #if canImport(AppTrackingTransparency)
        if trackingObservation == nil {
            trackingObservation = GMPrivacy.observeATTStatus { [weak self] status in
                self?.reapplyDataSharing(trackingStatus: TrackingAuthorizationStatus(from: status))
            }
        }
        #endif
    }

    /// Observers run off the actor, so the re-apply hops back onto it.
    nonisolated func reapplyDataSharing(trackingStatus: TrackingAuthorizationStatus) {
        Task { [weak self] in
            await self?.applyDataSharing(trackingStatus: trackingStatus)
        }
    }

    static func currentTrackingStatus() -> TrackingAuthorizationStatus {
        #if canImport(AppTrackingTransparency)
        if #available(iOS 14, *) {
            return TrackingAuthorizationStatus(from: GMPrivacy.attStatus)
        }
        #endif
        return .unavailable
    }
}
