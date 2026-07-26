import Foundation

/// How much interpretation the user wants on top of the raw observation
/// (contract §4). `.factual` is the default and never overstates causality;
/// `.encouraging` adds restrained framing only when logging is stable;
/// `.minimal` suppresses interpretation entirely, leaving the manual delay.
public enum PresentationMode: String, CaseIterable, Codable, Sendable {
    case factual, encouraging, minimal
    public static let `default`: PresentationMode = .factual
}
