import XCTest
@testable import Puffley

/// Choosing which "Other options" appear during a craving, and shipping fewer by
/// default (Settings "During a craving").
final class TinyActionEnablementTests: XCTestCase {

    private func freshStore() -> UserDefaultsTinyActionStore {
        let suite = "tinyactions.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return UserDefaultsTinyActionStore(defaults: defaults)
    }

    func testShipsFewerEnabledByDefault() {
        let store = freshStore()
        let enabled = store.enabledActions().map(\.id)
        // The reduced default: water, walk, gum — NOT stretch or teeth.
        XCTAssertEqual(Set(enabled), UserDefaultsTinyActionStore.defaultEnabledIDs)
        XCTAssertLessThan(enabled.count, TinyActionCatalog.defaults.count, "fewer than every action")
        XCTAssertTrue(store.isEnabled("water"))
        XCTAssertFalse(store.isEnabled("stretch"))
        XCTAssertFalse(store.isEnabled("teeth"))
    }

    func testEnablingAndDisablingPersists() {
        let store = freshStore()
        store.setEnabled("stretch", true)
        XCTAssertTrue(store.isEnabled("stretch"))
        XCTAssertTrue(store.enabledActions().contains { $0.id == "stretch" })

        store.setEnabled("water", false)
        XCTAssertFalse(store.isEnabled("water"))
        XCTAssertFalse(store.enabledActions().contains { $0.id == "water" })
        // Others are unchanged by a single toggle.
        XCTAssertTrue(store.isEnabled("walk"))
    }

    func testAllOrderPreservedInEnabledSubset() {
        let store = freshStore()
        store.setEnabled("teeth", true)   // enable everything
        store.setEnabled("stretch", true)
        XCTAssertEqual(store.enabledActions().map(\.id), TinyActionCatalog.defaults.map(\.id))
    }

    @MainActor
    func testCravingFlowOnlyOffersEnabledActions() {
        let store = freshStore()
        store.setEnabled("water", false)   // leave walk, gum enabled
        let state = CravingState(store: InMemoryCravingStore(),
                                 notifications: NoopNotificationScheduler(),
                                 tinyActionStore: store)
        let tinyIDs = state.otherOptions.compactMap { kind -> String? in
            if case .tinyAction(let id) = kind { return id }
            return nil
        }
        XCTAssertFalse(tinyIDs.contains("water"), "disabled action is not offered")
        XCTAssertFalse(tinyIDs.contains("stretch"), "default-off action is not offered")
        XCTAssertTrue(tinyIDs.contains("walk"))
        // The always-available core moves remain.
        XCTAssertTrue(state.otherOptions.contains { $0.code == "hold" })
    }

    func testInMemoryStoreDefaultsToAllEnabled() {
        // Existing tests/previews must see every action (no behaviour change).
        let store = InMemoryTinyActionStore()
        XCTAssertEqual(store.enabledActions().count, store.all().count)
        store.setEnabled("walk", false)
        XCTAssertFalse(store.enabledActions().contains { $0.id == "walk" })
    }

    @MainActor
    func testAddAndRemoveCustomActivity() {
        let store = freshStore()
        let options = CravingOptionsState(store: store)
        let before = options.actions.count

        XCTAssertTrue(options.addCustom(label: "  Call a friend  ", systemImage: "phone"))
        XCTAssertEqual(options.actions.count, before + 1)
        let custom = options.actions.first { $0.label == "Call a friend" }!
        XCTAssertTrue(custom.isCustom)
        XCTAssertTrue(options.isEnabled(custom), "a new activity is on by default")
        XCTAssertTrue(store.isEnabled(custom.id), "enabled in the shared store the flow reads")

        // Blank and duplicate (case-insensitive) are rejected — the list stays tidy.
        XCTAssertFalse(options.addCustom(label: "   ", systemImage: "phone"))
        XCTAssertFalse(options.addCustom(label: "call a friend", systemImage: "leaf"))
        XCTAssertEqual(options.actions.count, before + 1)

        // Custom activities are removable; built-in defaults are not.
        options.removeCustom(custom)
        XCTAssertFalse(options.actions.contains { $0.id == custom.id })
        let water = options.actions.first { $0.id == "water" }!
        options.removeCustom(water)
        XCTAssertTrue(options.actions.contains { $0.id == "water" }, "defaults are protected")
    }

    @MainActor
    func testCustomActivitySurfacesInCravingFlow() {
        let store = freshStore()
        CravingOptionsState(store: store).addCustom(label: "Call a friend", systemImage: "phone")
        let state = CravingState(store: InMemoryCravingStore(),
                                 notifications: NoopNotificationScheduler(),
                                 tinyActionStore: store)
        let labels = state.otherOptions.map { state.optionLabel($0) }
        XCTAssertTrue(labels.contains { $0.lowercased().contains("call a friend") },
                      "a person's own activity is offered during a craving")
    }

    @MainActor
    func testOptionsStateTogglesThroughToStore() {
        let store = freshStore()
        let options = CravingOptionsState(store: store)
        let stretch = options.actions.first { $0.id == "stretch" }!
        XCTAssertFalse(options.isEnabled(stretch))
        options.setEnabled(stretch, true)
        XCTAssertTrue(options.isEnabled(stretch))
        XCTAssertTrue(store.isEnabled("stretch"), "the toggle reached the shared store")
    }
}
