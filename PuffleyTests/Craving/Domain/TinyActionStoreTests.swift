import XCTest
@testable import Puffley

/// `UserDefaultsTinyActionStore` persists only user-created actions; the built-in
/// `TinyActionCatalog.defaults` are always present, never removable, and never
/// shadowed (craving-recommendation contract §1).
final class TinyActionStoreTests: XCTestCase {

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "test.tinyactions.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    private func makeStore() -> UserDefaultsTinyActionStore {
        UserDefaultsTinyActionStore(defaults: defaults)
    }

    func testAllStartsWithDefaultsOnly() {
        XCTAssertEqual(makeStore().all(), TinyActionCatalog.defaults)
    }

    func testAddAppendsAfterDefaultsAndForcesCustom() {
        let store = makeStore()
        store.add(TinyAction(id: "breathe", label: "Take five breaths", systemImage: "wind", isCustom: false))
        let all = store.all()
        XCTAssertEqual(Array(all.prefix(TinyActionCatalog.defaults.count)), TinyActionCatalog.defaults)
        let added = try? XCTUnwrap(all.last)
        XCTAssertEqual(added?.id, "breathe")
        XCTAssertEqual(added?.isCustom, true, "a user-created action is always isCustom")
    }

    func testAddPersistsAcrossStoreInstances() {
        makeStore().add(TinyAction(id: "breathe", label: "Take five breaths", systemImage: "wind"))
        // A fresh store over the same defaults must see it (durable persistence).
        XCTAssertTrue(makeStore().all().contains { $0.id == "breathe" })
    }

    func testAddIgnoresDuplicateCustomID() {
        let store = makeStore()
        store.add(TinyAction(id: "breathe", label: "Take five breaths", systemImage: "wind"))
        store.add(TinyAction(id: "breathe", label: "Different label", systemImage: "leaf"))
        XCTAssertEqual(store.all().filter { $0.id == "breathe" }.count, 1)
        XCTAssertEqual(store.all().last?.label, "Take five breaths", "first write wins")
    }

    func testAddNeverShadowsABuiltInID() {
        let store = makeStore()
        store.add(TinyAction(id: "walk", label: "Hijack the walk id", systemImage: "hare"))
        XCTAssertEqual(store.all(), TinyActionCatalog.defaults, "a default id can't be added")
    }

    func testRemoveDropsACustomAction() {
        let store = makeStore()
        store.add(TinyAction(id: "breathe", label: "Take five breaths", systemImage: "wind"))
        store.remove(id: "breathe")
        XCTAssertEqual(store.all(), TinyActionCatalog.defaults)
    }

    func testRemoveNeverDropsABuiltIn() {
        let store = makeStore()
        store.remove(id: "walk")
        XCTAssertTrue(store.all().contains { $0.id == "walk" }, "built-in defaults are never removable")
    }
}
