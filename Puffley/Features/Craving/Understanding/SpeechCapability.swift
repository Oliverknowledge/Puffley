import Foundation
import Speech

/// Speech authorization, normalised (craving-understanding contract §8).
public enum SpeechAuthorization: Equatable, Sendable {
    case notDetermined, authorized, denied, restricted
}

/// A runtime snapshot of speech-input capability (U2). We NEVER assume on-device
/// transcription — it is detected per-locale — and only claim "stays on your
/// device" on the verified on-device path.
public struct SpeechAvailability: Equatable, Sendable {
    /// A recognizer exists for the locale and is currently available.
    public let isSupported: Bool
    /// That recognizer supports on-device recognition for this locale.
    public let isOnDevice: Bool
    public let authorization: SpeechAuthorization

    public init(isSupported: Bool, isOnDevice: Bool, authorization: SpeechAuthorization) {
        self.isSupported = isSupported
        self.isOnDevice = isOnDevice
        self.authorization = authorization
    }

    /// The mic affordance may be shown (not yet denied/restricted).
    public var canOfferDictation: Bool {
        isSupported && authorization != .denied && authorization != .restricted
    }
    /// Dictation can start right now.
    public var canDictate: Bool { isSupported && authorization == .authorized }
    /// True ONLY on the verified on-device path — and only then may the UI claim
    /// "stays on your device".
    public var isPrivateOnDevice: Bool { canDictate && isOnDevice }

    public static let unavailable = SpeechAvailability(isSupported: false, isOnDevice: false,
                                                       authorization: .notDetermined)
}

/// Probes the Speech framework for the current capability (U2). Detection is
/// runtime and locale-specific; nothing here assumes availability.
public enum SpeechCapability {

    /// The current capability for `locale`, WITHOUT prompting for permission.
    public static func current(locale: Locale = .current) -> SpeechAvailability {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            return .unavailable
        }
        return SpeechAvailability(isSupported: true,
                                  isOnDevice: recognizer.supportsOnDeviceRecognition,
                                  authorization: normalize(SFSpeechRecognizer.authorizationStatus()))
    }

    /// Request speech authorization; returns the resulting normalised status.
    public static func requestAuthorization() async -> SpeechAuthorization {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: normalize(status))
            }
        }
    }

    static func normalize(_ status: SFSpeechRecognizerAuthorizationStatus) -> SpeechAuthorization {
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }
}
