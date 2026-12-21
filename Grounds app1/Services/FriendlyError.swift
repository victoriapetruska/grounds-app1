import Foundation
import CloudKit
import StoreKit
import CoreLocation

/// Turns any thrown error into one short sentence a person can act on:
/// what didn't work, then what to do about it. The raw error goes to the
/// console for debugging and is never shown in the UI.
nonisolated enum FriendlyError {

    /// - Parameter action: what the user was doing, phrased to follow "Couldn't …",
    ///   e.g. "send the challenge" → "Couldn't send the challenge. You're offline…"
    static func message(_ error: Error, couldnt action: String) -> String {
        print("[Grounds] Couldn't \(action): \(error)")
        return "Couldn't \(action). \(advice(for: error))"
    }

    /// True for errors that mean "the person backed out", which should never show a message.
    static func isCancellation(_ error: Error) -> Bool {
        if let sk = error as? StoreKitError, case .userCancelled = sk { return true }
        if error is CancellationError { return true }
        if (error as? URLError)?.code == .cancelled { return true }
        return false
    }

    private static let offline = "You're offline. Check your connection and try again."

    static func advice(for error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure:
                return offline
            case .notAuthenticated:
                return "Sign in to iCloud in Settings, then try again."
            case .quotaExceeded:
                return "Your iCloud storage is full."
            case .serviceUnavailable, .requestRateLimited, .zoneBusy:
                return "iCloud is busy right now. Try again in a minute."
            case .permissionFailure:
                return "Grounds doesn't have permission for that yet."
            default:
                break
            }
        }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
                 .timedOut, .cannotConnectToHost, .cannotFindHost:
                return offline
            default:
                break
            }
        }
        if let sk = error as? StoreKitError {
            switch sk {
            case .networkError:
                return offline
            case .notAvailableInStorefront:
                return "It isn't available in your country's App Store yet."
            case .notEntitled:
                return "This Apple ID doesn't have that subscription."
            default:
                break
            }
        }
        return "Please try again."
    }
}
