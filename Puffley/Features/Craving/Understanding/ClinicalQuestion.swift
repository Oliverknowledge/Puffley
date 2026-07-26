import Foundation

/// A question Puffley declined to answer, kept so the person can take it to
/// someone who *can* answer it (the medication boundary).
///
/// ## Why raw words are stored here
/// Craving words are never persisted (craving-understanding U6) — the trigger is
/// kept, the sentence is dropped. This is the one deliberate exception, and it is
/// narrow: the person asked something they need an answer to, and losing the
/// wording loses the question. It is written to a store of its own, on this
/// device only, is never sent anywhere, and the person can delete any of it.
public struct ClinicalQuestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Exactly what the person typed — it has to survive to the appointment.
    public let text: String
    public let askedAt: Date

    public init(id: UUID = UUID(), text: String, askedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.askedAt = askedAt
    }
}

/// Persistence for saved clinical questions. Small and self-contained: save,
/// read back newest-first, delete one.
public protocol ClinicalQuestionStore: Sendable {
    func save(_ question: ClinicalQuestion) throws
    /// Newest first — the last thing you asked is the thing you're about to forget.
    func all() throws -> [ClinicalQuestion]
    func delete(id: UUID) throws
}

/// Offline-safe store for previews and tests (and the fallback if SwiftData can't
/// be opened — a boundary that can't persist must still be able to refuse).
public final class InMemoryClinicalQuestionStore: ClinicalQuestionStore, @unchecked Sendable {
    private var questions: [ClinicalQuestion]
    private let lock = NSLock()

    public init(_ questions: [ClinicalQuestion] = []) { self.questions = questions }

    public func save(_ question: ClinicalQuestion) {
        lock.lock(); defer { lock.unlock() }
        questions.append(question)
    }

    public func all() -> [ClinicalQuestion] {
        lock.lock(); defer { lock.unlock() }
        return questions.sorted { $0.askedAt > $1.askedAt }
    }

    public func delete(id: UUID) {
        lock.lock(); defer { lock.unlock() }
        questions.removeAll { $0.id == id }
    }
}

/// The single medication-boundary response: save the question, then refuse warmly
/// and specifically. Both understanding providers call this, so the wording and
/// the saving can never drift apart between the online and offline paths.
public enum MedicationBoundary {

    /// Refuse, explain, save. `trigger`/`confidence` stay `.unknown`/`.low` so the
    /// Engine's move is left exactly as it was — a clinical question is not
    /// evidence about the craving.
    ///
    /// - Parameter plan: the active Continuity Plan, resolved here rather than at the
    ///   call sites so the online and offline providers can never drift apart. It can
    ///   only change the *wording* — whether a clinician may be named — and never
    ///   whether the refusal happens. With no plan the copy is byte-identical to what
    ///   standalone Puffley has always said.
    public static func result(for text: String, store: ClinicalQuestionStore,
                              now: Date = Date(),
                              plan: ContinuityPlan? = DefaultContinuityPlanStore.activePlan()) -> UnderstandingResult {
        let question = ClinicalQuestion(text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                        askedAt: now)
        var saved = true
        do { try store.save(question) } catch { saved = false }
        return UnderstandingResult(message: ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: saved),
                                   trigger: .unknown, confidence: .low,
                                   source: .onDevice, safetyFlag: .none)
    }

    /// Warm, specific, and honest about *why*. Never "I can't help with that" —
    /// a bare refusal reads as a shrug, and the person still has the question.
    /// Denylist-clean by construction (`ProhibitedLanguage`): the boundary must
    /// not itself utter the language it exists to keep out.
    public enum Copy {
        /// Standalone Puffley's refusal: no clinician is named, because there may not
        /// be one. `ContinuityRefusalCopy` swaps this for a clinician-authored line
        /// *only* when an active plan actually says so.
        public static let refusalOpener =
            "That's one for your GP or pharmacist — medication isn't mine to advise on."
        public static let savedCloser = "I've saved it so you don't lose it."
        /// Used only if the save failed; the refusal still stands, the promise doesn't.
        public static let notSavedCloser = "Worth writing it down so you don't lose it."

        public static let refusalSaved = "\(refusalOpener) \(savedCloser)"
        public static let refusalNotSaved = "\(refusalOpener) \(notSavedCloser)"

        /// The saved-questions surface. Standalone-first: "someone" — Puffley never
        /// renders a clinician-shaped hole for a clinician who may not exist.
        public static let listTitle = "Questions to ask someone"
        public static let listIntro =
            "Things you asked Puffley that belong with a GP, pharmacist, or nurse. They stay on this device."
        public static let listEmpty =
            "Nothing here yet. If you ask Puffley something medical, it keeps the question for you."
    }
}
