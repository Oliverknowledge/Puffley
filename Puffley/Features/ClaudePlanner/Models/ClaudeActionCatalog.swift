import Foundation

/// The fixed, app-defined allowlist of coping actions Claude may select from
/// (claude-planner-api-contract §4). Generic, non-clinical, non-prescriptive.
/// Claude receives these ids/labels in the packet and may only return an id from
/// here; the validator rejects anything else (§3.4). Ids are stable — never
/// reuse an id for a different meaning.
public enum ClaudeActionCatalog {
    public static let replacement: [AllowedAction] = [
        AllowedAction(id: "cold-drink", label: "Have a cold drink"),
        AllowedAction(id: "short-walk", label: "Take a short walk"),
        AllowedAction(id: "deep-breaths", label: "Take five slow breaths"),
        AllowedAction(id: "brush-teeth", label: "Brush your teeth"),
        AllowedAction(id: "chew-gum", label: "Chew some gum"),
        AllowedAction(id: "hands-busy", label: "Keep your hands busy"),
    ]

    public static let environmental: [AllowedAction] = [
        AllowedAction(id: "move-vape", label: "Put your vape somewhere less immediate"),
        AllowedAction(id: "change-room", label: "Move to a different room"),
        AllowedAction(id: "step-outside", label: "Step outside for a moment"),
    ]

    public static func replacementLabel(_ id: String) -> String? {
        replacement.first { $0.id == id }?.label
    }
    public static func environmentalLabel(_ id: String) -> String? {
        environmental.first { $0.id == id }?.label
    }
    public static var replacementIDs: Set<String> { Set(replacement.map(\.id)) }
    public static var environmentalIDs: Set<String> { Set(environmental.map(\.id)) }
}

/// Shared 12-hour window rendering ("4–6 PM", "10 PM–12 AM") so the packet label
/// matches what the Recovery card shows. Mirrors the Recovery copy's format.
public enum ClaudeWindowText {
    public static func label(startHour: Int, endHour: Int) -> String {
        let s = clock(startHour), e = clock(endHour)
        return s.period == e.period ? "\(s.hour)–\(e.hour) \(e.period)" : "\(s.hour) \(s.period)–\(e.hour) \(e.period)"
    }
    private static func clock(_ hour: Int) -> (hour: Int, period: String) {
        let period = (hour % 24) < 12 ? "AM" : "PM"
        let mod = hour % 12
        return (mod == 0 ? 12 : mod, period)
    }
}
