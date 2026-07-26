import Foundation

/// One crisis support resource — a name, a human instruction, and optional dial/
/// text actions (craving-understanding contract §6, U4).
public struct CrisisResource: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let telNumber: String?      // digits for a `tel:` action, e.g. "116123"
    public let smsBody: String?        // prefilled text, when the resource is a text line
    public let smsNumber: String?      // short code for an `sms:` action, e.g. "85258"

    public init(id: String, name: String, detail: String,
                telNumber: String? = nil, smsBody: String? = nil, smsNumber: String? = nil) {
        self.id = id; self.name = name; self.detail = detail
        self.telNumber = telNumber; self.smsBody = smsBody; self.smsNumber = smsNumber
    }
}

/// Locale-aware crisis resources (U4). Resolves from the app's active region; falls
/// back to a NEUTRAL entry that never invents a locale-specific number. The app
/// NEVER claims to detect, assess, or manage a crisis — it only offers these.
public enum CrisisResources {

    public static func current(region: String? = Locale.current.region?.identifier) -> [CrisisResource] {
        switch region?.uppercased() {
        case "GB":
            return [
                CrisisResource(id: "samaritans", name: "Samaritans",
                               detail: "Free, 24/7 — call 116 123", telNumber: "116123"),
                CrisisResource(id: "shout", name: "Shout",
                               detail: "Text SHOUT to 85258", smsBody: "SHOUT", smsNumber: "85258"),
                CrisisResource(id: "emergency-gb", name: "Emergency",
                               detail: "If you're in immediate danger, call 999", telNumber: "999"),
            ]
        case "US":
            return [
                CrisisResource(id: "988", name: "988 Suicide & Crisis Lifeline",
                               detail: "Call or text 988 — free, 24/7", telNumber: "988"),
                CrisisResource(id: "emergency-us", name: "Emergency",
                               detail: "If you're in immediate danger, call 911", telNumber: "911"),
            ]
        default:
            // No locale-specific number invented for unmapped regions.
            return [
                CrisisResource(id: "emergency-generic", name: "Emergency services",
                               detail: "If you're in immediate danger, contact your local emergency number."),
                CrisisResource(id: "findahelpline", name: "Find a helpline",
                               detail: "findahelpline.com lists free support lines in your country."),
            ]
        }
    }
}
