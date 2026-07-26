import Foundation

/// Drives the Settings "During a craving" section: which Tiny Actions are offered
/// as "Other options" in the craving flow. Reads/writes the shared `TinyActionStore`
/// the craving flow uses, so a toggle here changes what appears there. Pure view
/// model — the persistence lives in the store.
@MainActor
@Observable
public final class CravingOptionsState {
    private let store: TinyActionStore

    /// Most custom activities a person can add — a soft cap that keeps the craving
    /// list manageable.
    public static let maxCustom = 10

    /// Every available action (defaults + any custom), in display order.
    public private(set) var actions: [TinyAction]
    /// The enabled ids — observable, so toggling updates the toggles immediately.
    public private(set) var enabledIDs: Set<String>

    public init(store: TinyActionStore) {
        self.store = store
        let all = store.all()
        self.actions = all
        self.enabledIDs = Set(all.filter { store.isEnabled($0.id) }.map(\.id))
    }

    public func isEnabled(_ action: TinyAction) -> Bool { enabledIDs.contains(action.id) }

    public func setEnabled(_ action: TinyAction, _ enabled: Bool) {
        store.setEnabled(action.id, enabled)
        if enabled { enabledIDs.insert(action.id) } else { enabledIDs.remove(action.id) }
    }

    public var enabledCount: Int { enabledIDs.count }

    // MARK: - Custom activities

    public var customCount: Int { actions.filter(\.isCustom).count }
    public var canAddMore: Bool { customCount < Self.maxCustom }

    /// Add a person's own activity. Trims the label, skips blanks/duplicates, marks
    /// it enabled so it shows up straight away, and refreshes the list.
    @discardableResult
    public func addCustom(label rawLabel: String, systemImage: String) -> Bool {
        let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, canAddMore else { return false }
        // A duplicate label (case-insensitive) is a no-op, so the list stays tidy.
        guard !actions.contains(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame }) else { return false }

        let id = "custom." + UUID().uuidString.prefix(8)
        store.add(TinyAction(id: id, label: label, systemImage: systemImage, isCustom: true))
        store.setEnabled(id, true)
        reload()
        return true
    }

    /// Remove a custom activity (built-in defaults are never removable).
    public func removeCustom(_ action: TinyAction) {
        guard action.isCustom else { return }
        store.remove(id: action.id)
        reload()
    }

    private func reload() {
        actions = store.all()
        enabledIDs = Set(actions.filter { store.isEnabled($0.id) }.map(\.id))
    }

    // MARK: - Previews

    public static func preview() -> CravingOptionsState {
        let store = InMemoryTinyActionStore()
        store.setEnabled("stretch", false)
        store.setEnabled("teeth", false)
        return CravingOptionsState(store: store)
    }
}
