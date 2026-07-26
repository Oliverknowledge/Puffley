import Foundation
import SwiftData

/// The SwiftData record behind a saved clinical question. All fields defaulted,
/// no relationships, no `@Attribute(.unique)` — same CloudKit-safe shape as
/// `CravingModel` / `PuffEntryModel`.
@Model
public final class ClinicalQuestionModel {
    public var id: UUID = UUID()
    public var text: String = ""
    public var askedAt: Date = Date.distantPast

    public init(id: UUID = UUID(), text: String = "", askedAt: Date = .distantPast) {
        self.id = id
        self.text = text
        self.askedAt = askedAt
    }

    public var asQuestion: ClinicalQuestion {
        ClinicalQuestion(id: id, text: text, askedAt: askedAt)
    }
}

/// Real persistence for `ClinicalQuestionStore`, in its own `ModelContainer`/file
/// — the questions a person is taking to a clinician are kept apart from craving
/// history, and deleting one touches nothing else. Each call opens its own
/// `ModelContext` against the shared, `Sendable` container, matching
/// `SwiftDataCravingStore`.
public final class SwiftDataClinicalQuestionStore: ClinicalQuestionStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([ClinicalQuestionModel.self])
        let storeURL = SharedStore.url(for: "ClinicalQuestions.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func save(_ question: ClinicalQuestion) throws {
        let context = ModelContext(container)
        context.insert(ClinicalQuestionModel(id: question.id, text: question.text,
                                             askedAt: question.askedAt))
        try context.save()
    }

    public func all() throws -> [ClinicalQuestion] {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<ClinicalQuestionModel>(
            sortBy: [SortDescriptor(\.askedAt, order: .reverse)])
        return try context.fetch(descriptor).map(\.asQuestion)
    }

    public func delete(id: UUID) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<ClinicalQuestionModel>()
        guard let model = try context.fetch(descriptor).first(where: { $0.id == id }) else { return }
        context.delete(model)
        try context.save()
    }
}

/// The store the understanding providers write to when nobody injects one.
///
/// A process-wide default rather than constructor injection because the boundary
/// has to hold on *every* path into the providers, including the ones built with
/// `OnDeviceUnderstandingProvider()` in the app's own wiring. Resolved once,
/// lazily, and falls back to in-memory so a store that won't open downgrades the
/// promise ("I've saved it") rather than the refusal itself.
public enum DefaultClinicalQuestionStore {
    public static let shared: ClinicalQuestionStore = {
        guard let container = try? SwiftDataClinicalQuestionStore.makeDefaultContainer() else {
            return InMemoryClinicalQuestionStore()
        }
        return SwiftDataClinicalQuestionStore(container: container)
    }()
}
