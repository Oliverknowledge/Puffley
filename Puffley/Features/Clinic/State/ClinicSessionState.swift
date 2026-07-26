import Foundation
import Observation

/// The consultation, from consent to a scannable plan.
///
/// One state machine owns the whole flow because the flow has one invariant that
/// crosses every step: **authority only ever moves forward, and only a person moves
/// it.** The AI can produce a draft; it cannot mark a draft verified. The patient can
/// verify; only the clinician can approve. Nothing becomes a plan without both. Spread
/// across seven screens those rules would be seven chances to get it wrong; here they
/// are one `advance` per gate and a `Phase` that cannot express the wrong order.
///
/// **Everything degrades to writing the plan by hand.** Every network step has a
/// failure path that lands on the review screen with an empty draft rather than a dead
/// end. A clinic where the wifi is down is a clinic that still needs to issue plans,
/// and a feature that stops working when the model is unreachable is one nobody
/// depends on.
@MainActor
@Observable
public final class ClinicSessionState: Identifiable {

    /// Identity for `fullScreenCover(item:)`. Per-instance and never derived from the
    /// phase — an id that changed as the consultation progressed would tear down and
    /// rebuild the presentation mid-recording.
    public nonisolated let id = UUID()

    /// Where the consultation has got to. The order is the authority order, and each
    /// case carries exactly what that step needs — a phase cannot hold a draft it has
    /// no business having.
    /// Who is asking, which decides what answering does.
    ///
    /// A `.model` question means the extraction could not finish, so the answer goes
    /// back for a second pass. A `.taperPace` question is the app filling in one field
    /// on a draft that is already complete — sending that back would re-extract a
    /// settled consultation and give the model a second chance to change its mind about
    /// everything else.
    public enum ClarificationOrigin: Equatable, Sendable {
        case model
        case taperPace
    }

    public enum Phase: Equatable {
        /// Explaining what will be recorded, before the microphone is touched.
        case consent
        case recording
        /// Audio captured, turning it into a transcript.
        case transcribing
        /// Transcript in hand, reading the plan out of it.
        case extracting
        /// One or two questions the extraction genuinely could not resolve, or the one
        /// question the app asks for itself (`ClarificationOrigin`).
        case clarifying([ClarificationQuestion], origin: ClarificationOrigin = .model)
        /// Answering the questions, then extracting again.
        case reExtracting
        /// The draft, editable. Everything up to here is reversible.
        case review
        /// "This is what Puffley understood" — shown to the patient.
        case patientVerification
        /// The clinician's own confirmation. The last gate.
        case clinicianApproval
        /// Approved. There is now a plan.
        case handoff(ContinuityPlan, code: String)
        case failed(String)
    }

    public private(set) var phase: Phase = .consent
    public private(set) var draft: ConsultationDraft?
    /// Items dropped because their evidence did not hold up on this device. Shown on
    /// the review screen — an item vanishing silently is the opacity this feature
    /// exists to remove.
    public private(set) var droppedItems: [ConsultationGrounding.GroundingReport.Dropped] = []
    public private(set) var transcript: ConsultationTranscript?
    public private(set) var speakerConfidence: TranscriptionResult.SpeakerConfidence = .high

    /// True once an approved plan has actually been written to this device's store.
    ///
    /// Set only after a successful write, so the handoff screen states what is true
    /// rather than what was attempted. A plan that failed to save never reaches
    /// handoff at all.
    public private(set) var planActivatedOnThisDevice = false
    /// True once the patient has said "yes, that's what I meant". Purely a record of
    /// what happened — it gates the approval step, and it is never set by anything but
    /// a tap.
    public private(set) var patientVerified = false

    public var patientFirstName = ""
    public var clinicianName = ""

    public let recorder = ConsultationRecorder()
    private let transcriber: ConsultationTranscribing
    private let extractor: ConsultationExtracting
    private var answers: [ClarificationAnswer] = []
    /// Whether the clinician has already been asked.
    ///
    /// Tracked explicitly rather than inferred from `answers.isEmpty`: **skipping also
    /// produces no answers**, so keying the "asked once" rule off the answers meant a
    /// clinician who skipped was shown the identical question again, forever. The
    /// distinction that matters is "have we asked?", not "did they reply?".
    private var hasAskedForClarification = false
    private var work: Task<Void, Never>?

    /// Where an approved plan is activated.
    ///
    /// The consultation happens **on the patient's own phone** (Settings → For
    /// clinicians), so the plan's destination is this device. Injected rather than
    /// reached for statically so tests and previews never touch real persistence.
    private let planStore: ContinuityPlanStore

    /// The store a session uses when the caller names none.
    ///
    /// Under XCTest this is a fresh in-memory store, never the process-wide one. That
    /// is the same rule `DefaultContinuityPlanStore` already applies to itself, and for
    /// the same reason, one step further along: approving a plan changes what Puffley
    /// *says* everywhere, so a clinic test that reached the shared store would leave
    /// "Dr Chen" sitting in the medication refusal that `MedicationBoundaryTests`
    /// asserts on. A test that wants to observe the write injects its own.
    private static var defaultPlanStore: ContinuityPlanStore {
        isUnderTest ? InMemoryContinuityPlanStore() : DefaultContinuityPlanStore.shared
    }

    /// Running inside an XCTest bundle. Used to keep process-wide resources — the plan
    /// store, the microphone permission alert — out of unit tests, where anything that
    /// outlives a single test contaminates the ones after it.
    static var isUnderTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Puffley's voice for the clarification conversation. Silent by default so tests
    /// and previews never reach the network or the speaker.
    private let speaker: ConsultationSpeaking

    /// Where an approved plan's goal is recorded. `nil` in tests and previews, so
    /// approving a plan there never writes to the real store.
    private let goalStore: RecoveryGoalStore?

    /// Where the taper the app **runs** on lives. `nil` in tests and previews.
    ///
    /// Without this, approving a plan changed what every screen *said* and nothing about
    /// what the app *did*: the plan document and the goal were written, so "Dr Chen
    /// agreed — 5 a day" appeared on the Passport, while Today kept computing "puffs left"
    /// from whatever baseline onboarding had guessed. See `ContinuityTaperActivation`.
    private let onboardingStore: OnboardingStore?

    public init(transcriber: ConsultationTranscribing = HTTPConsultationClient(),
                extractor: ConsultationExtracting = HTTPConsultationClient(),
                clinicianName: String = "",
                planStore: ContinuityPlanStore? = nil,
                speaker: ConsultationSpeaking = SilentConsultationSpeaker(),
                goalStore: RecoveryGoalStore? = nil,
                onboardingStore: OnboardingStore? = nil) {
        self.goalStore = goalStore
        self.onboardingStore = onboardingStore
        self.transcriber = transcriber
        self.extractor = extractor
        self.clinicianName = clinicianName
        self.planStore = planStore ?? Self.defaultPlanStore
        self.speaker = speaker
    }

    // MARK: - Recording

    /// Consent granted. This is the only place the microphone is asked for, and it
    /// happens on a tap with the explanation already on screen.
    public func beginRecording() async {
        guard phase == .consent else { return }
        if !ConsultationRecorder.microphoneGranted {
            guard await ConsultationRecorder.requestMicrophone() else {
                phase = .failed(ConsultationRecorder.RecorderError.microphoneDenied.message)
                return
            }
        }
        guard recorder.start() else {
            if case .failed(let error) = recorder.state { phase = .failed(error.message) }
            else { phase = .failed(ConsultationRecorder.RecorderError.couldNotStart.message) }
            return
        }
        phase = .recording
    }

    /// The consultation is over. Transcribe, then extract.
    public func finishRecording() {
        guard phase == .recording, let audio = recorder.stop() else {
            if case .failed(let error) = recorder.state { phase = .failed(error.message) }
            return
        }
        phase = .transcribing
        work = Task { await self.transcribeThenExtract(audio) }
    }

    /// Abandon the consultation and delete the audio. Everything is discarded — a
    /// clinician who cancels has decided this should not have been recorded.
    public func cancel() {
        work?.cancel()
        recorder.cancel()
        draft = nil
        transcript = nil
        droppedItems = []
        answers = []
        // Reset with everything else: the next consultation in this session is a
        // different appointment and has its own right to be asked.
        hasAskedForClarification = false
        patientVerified = false
        phase = .consent
    }

    private func transcribeThenExtract(_ audio: URL) async {
        do {
            let result = try await transcriber.transcribe(audio: audio)
            guard !Task.isCancelled else { return }
            // The audio has served its purpose the moment the transcript exists.
            // Keeping a recording of a patient beyond that point would be holding
            // clinical audio for no reason anyone consented to.
            recorder.discardAudio()
            transcript = result.transcript
            speakerConfidence = result.speakerConfidence
            phase = .extracting
            await runExtraction()
        } catch let error as ConsultationClientError {
            guard !Task.isCancelled else { return }
            phase = .failed(error.message)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(ConsultationClientError.network.message)
        }
    }

    private func runExtraction() async {
        guard let transcript else { return }
        do {
            let outcome = try await extractor.extract(transcript: transcript,
                                                      patientFirstName: patientFirstName,
                                                      answers: answers)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .needsClarification(let questions):
                // Only ever asked once. A second round would mean the extraction is
                // interviewing the clinician, and the promise this feature makes is
                // that it asks the minimum — so if the question did not resolve it,
                // the clinician finishes the plan on the review screen, where they can
                // see everything at once.
                //
                // If the extractor asks again with nothing to show, there is no draft
                // to fall back to, so a blank one is started rather than stranding the
                // clinician on a screen with no way forward.
                if hasAskedForClarification {
                    if draft == nil { startBlankDraft() } else { phase = .review }
                } else {
                    beginClarificationConversation(questions)
                }
            case .draft(let extracted):
                apply(extracted)
                // The one question the app asks for itself. After `apply`, which has
                // landed on `.review` with the draft in place — so skipping returns to
                // a populated screen rather than an empty one.
                askForPaceIfMissing()
                #if DEBUG
                // The demo route. `apply` has already set `draft`/`droppedItems` and
                // landed on `.review`, so overriding the phase here still leaves a
                // populated draft behind the conversation — which is what makes
                // "Skip this one" safe.
                forceClarificationIfRequested()
                #endif
            }
        } catch let error as ConsultationClientError {
            guard !Task.isCancelled else { return }
            phase = .failed(error.message)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(ConsultationClientError.network.message)
        }
    }

    /// Ground the draft on this device, then show it.
    private func apply(_ extracted: ConsultationDraft) {
        var prepared = extracted
        prepared.clinicianDisplayName = clinicianName
        prepared.patientFirstName = patientFirstName
        let report = ConsultationGrounding.ground(prepared)
        draft = report.draft
        droppedItems = report.dropped
        phase = .review
    }

    // MARK: - The clarification conversation

    /// Where the spoken conversation is up to.
    ///
    /// **One question at a time, and the clinician always holds the turn.** Puffley
    /// asks, listens, echoes back what it heard, and moves on. Nothing advances on a
    /// timer: `listening` ends when the clinician says it does, because a consulting
    /// room has pauses in it and cutting someone off mid-sentence to "help" would make
    /// this worse than typing.
    public enum ConversationTurn: Equatable, Sendable {
        /// Puffley is reading the question aloud.
        case asking
        /// Waiting for the clinician to start, or recording their reply.
        case listening(isRecording: Bool)
        /// Transcribing what they just said.
        case hearing
        /// Echoing the answer back — "Got it: four weeks." — before moving on.
        case confirming(String)
        /// Every question answered or skipped; the draft is being re-extracted.
        case done
    }

    /// The index of the question being discussed, and how far through the turn it is.
    /// `nil` outside the conversation.
    public private(set) var conversationIndex: Int = 0
    public private(set) var turn: ConversationTurn = .asking
    /// Answers gathered so far, in question order. Kept separately from `answers` until
    /// the conversation finishes so an abandoned conversation changes nothing.
    public private(set) var spokenAnswers: [ClarificationAnswer] = []
    /// The answer text for the current question, once heard. Shown on screen so the
    /// clinician can see what Puffley understood before it is used.
    public private(set) var heardAnswer: String?
    /// True when the clinician has asked to type instead. The conversation stops
    /// driving itself and the written fallback takes over.
    public private(set) var isTypingInstead = false

    /// Which question is being dictated, or `nil` when nothing is being recorded.
    /// The clarification screen uses this to show one live control at a time — two
    /// questions recording at once would produce one audio file and no way to say
    /// which answer it belonged to.
    public private(set) var dictatingQuestionID: String?
    /// True while a dictated answer is being transcribed.
    public private(set) var transcribingAnswerID: String?
    /// A dictation that failed, as something the screen can say. The typed field stays
    /// available throughout, so this is a note rather than a dead end.
    public private(set) var dictationError: String?

    /// Start dictating an answer to one question.
    ///
    /// **The same recorder and the same Scribe call as the consultation itself.** An
    /// answer spoken into the room is the same kind of artefact as the consultation
    /// that prompted it, so it goes through the pipeline that is already proven rather
    /// than a second, differently-behaved one.
    public func beginDictating(questionID: String) async {
        guard case .clarifying = phase, dictatingQuestionID == nil, transcribingAnswerID == nil else { return }
        dictationError = nil
        // Under XCTest the microphone is never really asked for. `requestRecordPermission`
        // puts a system alert on the simulator, and a system alert owns the screen: it
        // outlives the test that raised it, blocks the next test bundle from launching,
        // and turns into "early unexpected exit … crashed with signal kill" several
        // suites later — a failure that looks like a defect in whatever ran next. The
        // grant is assumed instead, which is the state these tests are describing
        // anyway; `ConsultationRecorder` is stubbed in them, so nothing records.
        //
        // Same rule and same reason as `defaultPlanStore` above: a unit test must not
        // reach a process-wide resource that outlives it.
        if !Self.isUnderTest, !ConsultationRecorder.microphoneGranted {
            guard await ConsultationRecorder.requestMicrophone() else {
                dictationError = ConsultationRecorder.RecorderError.microphoneDenied.message
                return
            }
        }
        // The consultation's own recording is finished and its audio discarded by now,
        // so the recorder is free — but it is left in `.finished`, and `start()` only
        // runs from `.idle`.
        recorder.cancel()
        guard recorder.start() else {
            dictationError = recorderMessage(default: ConsultationRecorder.RecorderError.couldNotStart.message)
            return
        }
        dictatingQuestionID = questionID
    }

    /// Stop dictating and transcribe what was said.
    ///
    /// Returns the recognised text, or `nil` if nothing usable was captured. The caller
    /// puts it in the field rather than this method answering on the clinician's
    /// behalf: a dictated answer is a draft of what they meant, and they get to read it
    /// before it becomes an instruction.
    public func finishDictating() async -> String? {
        guard let questionID = dictatingQuestionID else { return nil }
        dictatingQuestionID = nil

        guard let audio = recorder.stop() else {
            dictationError = recorderMessage(default: ConsultationRecorder.RecorderError.nothingRecorded.message)
            recorder.cancel()
            return nil
        }

        transcribingAnswerID = questionID
        defer { transcribingAnswerID = nil }
        do {
            let result = try await transcriber.transcribe(audio: audio)
            recorder.discardAudio()
            recorder.cancel()
            // An answer is one short utterance, not a conversation: the turns are
            // joined and the speaker labels dropped. Attribution matters for evidence
            // that must be traceable to a person; this is the clinician dictating into
            // their own field, and they are about to read it back.
            let spoken = result.transcript.turns
                .map(\.text)
                .joined(separator: " ")
                .trimmed
            guard !spoken.isEmpty else {
                dictationError = Copy.nothingHeard
                return nil
            }
            return spoken
        } catch let error as ConsultationClientError {
            recorder.discardAudio()
            recorder.cancel()
            dictationError = error.message
            return nil
        } catch {
            recorder.discardAudio()
            recorder.cancel()
            dictationError = ConsultationClientError.network.message
            return nil
        }
    }

    /// Abandon a dictation without transcribing it.
    public func cancelDictating() {
        guard dictatingQuestionID != nil else { return }
        dictatingQuestionID = nil
        recorder.cancel()
    }

    public func dismissDictationError() { dictationError = nil }

    /// The recorder's own message when it has one, so a specific fault (muted mic,
    /// nothing captured) is not flattened into a generic sentence.
    private func recorderMessage(default fallback: String) -> String {
        if case .failed(let error) = recorder.state { return error.message }
        return fallback
    }

    // MARK: - Entering the conversation

    /// Start a fresh spoken conversation over `questions`.
    ///
    /// The single entry point into `.clarifying`, so the two routes that reach it — the
    /// extractor asking for itself, and the DEBUG demo flag — cannot drift on which
    /// fields get reset. A conversation that resumed half-way through a previous one
    /// would ask a question the clinician has already answered.
    private func beginClarificationConversation(_ questions: [ClarificationQuestion],
                                                origin: ClarificationOrigin = .model) {
        // Only a model question counts as "the extraction already asked". The pace
        // question is the app's own, and must not spend the one clarification round the
        // extractor is allowed.
        if origin == .model { hasAskedForClarification = true }
        conversationIndex = 0
        turn = .asking
        spokenAnswers = []
        heardAnswer = nil
        isTypingInstead = false
        phase = .clarifying(questions, origin: origin)
    }

    /// The rate the plan needs and the consultation rarely states.
    ///
    /// **Asked by the app, not the model.** How fast to step down is a closed choice
    /// over three values, and asking a model to reliably remember to ask for it — when
    /// the same prompt tells it the strong default is no questions — would make the one
    /// guaranteed field the least reliable one. So the draft comes back, and if it
    /// carries numbers but no rate, the app asks. The existing conversation machinery
    /// (speech, listening, tappable options) drives it unchanged.
    ///
    /// Fires only when there is a taper: a consultation with no numbers has no curve to
    /// set a rate for, and asking anyway would be a question with no purpose.
    func askForPaceIfMissing() {
        guard case .review = phase, let draft, let taper = draft.taper,
              taper.weeklyReductionPercent == nil else { return }
        paceAttempts = 0
        askForPace(retrying: false)
    }

    /// Put the pace question on screen.
    ///
    /// `retrying` changes only the wording: a second ask names Puffley's mishearing
    /// rather than repeating the question as if the clinician had said nothing, which
    /// would read as though they were being ignored.
    private func askForPace(retrying: Bool) {
        beginClarificationConversation([
            ClarificationQuestion(
                id: Self.paceQuestionID,
                question: retrying ? PaceCopy.retryQuestion
                                   : PaceCopy.question(patient: patientFirstName),
                why: retrying ? PaceCopy.retryWhy : PaceCopy.why(clinician: clinicianName),
                options: TaperPace.allCases.map(PaceCopy.option))
        ], origin: .taperPace)
    }

    static let paceQuestionID = "taper-pace"

    /// Record the clinician's chosen rate and return to the review screen.
    ///
    /// Anything unrecognised leaves the rate unset rather than guessing: onboarding's
    /// own default then applies, which is the same outcome as a clinician who declined
    /// to answer. A rate is a clinical decision, so a half-heard word must not become
    /// one.
    private func applyTaperPace(_ answer: String, spoken: Bool = false) {
        guard let taper = draft?.taper else { phase = .review; return }

        if let pace = PaceCopy.pace(matching: answer) {
            paceAttempts = 0
            update {
                $0.taper = ContinuityPlan.Taper(
                    currentPerDay: taper.currentPerDay,
                    targetPerDay: taper.targetPerDay,
                    weeklyReductionPercent: Int((pace.weeklyReductionRate * 100).rounded()),
                    reachesPerDay: taper.reachesPerDay)
            }
            phase = .review
            return
        }

        // **A mishearing is not an answer.** Typed input is deliberate — if a clinician
        // writes something the app cannot read, taking them at their word and moving on
        // is right. Speech is different: a failed transcription means the question was
        // asked, the answer was given, and the app did not hear it. Defaulting there
        // would silently choose a taper the clinician never picked.
        //
        // So a spoken answer gets exactly one retry, worded as Puffley's failure rather
        // than theirs. A second miss falls back to the default, because a third attempt
        // is an interrogation and the review screen shows the rate as "Not set" anyway.
        paceAttempts += 1
        guard spoken, paceAttempts < 2 else {
            paceAttempts = 0
            phase = .review
            return
        }
        askForPace(retrying: true)
    }

    /// How many times the pace question has been answered unreadably. Reset whenever it
    /// is answered or abandoned, so a later consultation starts fresh.
    private var paceAttempts = 0

    enum PaceCopy {
        static func question(patient: String) -> String {
            let name = patient.trimmed
            // "How quickly should them cut down" — a name-shaped hole with a pronoun
            // dropped in reads worse than a sentence written without one.
            guard !name.isEmpty else { return "How quickly should they cut down each week?" }
            return "How quickly should \(name) cut down each week?"
        }

        /// The retry. Puffley owns the failure — "I didn't catch that", never "you were
        /// unclear" — and narrows to the three words that will match, so the second
        /// attempt is easier than the first.
        static let retryQuestion = "Sorry, I didn't catch that. Gentle, steady, or faster?"
        static let retryWhy = "Say one of those three, or tap it below."

        static func why(clinician: String) -> String {
            let who = clinician.trimmed.isEmpty ? "You" : clinician.trimmed
            return "\(who) didn't say a rate, and the plan needs one."
        }

        /// "Steady — 10% a week". The percentage is shown because it is the thing being
        /// chosen; the word alone would be three unlabelled speeds.
        static func option(_ pace: TaperPace) -> String {
            "\(pace.displayName) — \(Int((pace.weeklyReductionRate * 100).rounded()))% a week"
        }

        /// Match a tapped option or a spoken answer against the three paces. Matching on
        /// the name alone (not the percentage) so "steady", "let's go steady", and the
        /// full option label all land the same way.
        static func pace(matching answer: String) -> TaperPace? {
            let said = answer.lowercased()
            return TaperPace.allCases.first { said.contains($0.displayName.lowercased()) }
        }
    }

    // MARK: - Driving the conversation

    /// The questions currently being discussed, or `[]` outside the conversation.
    public var conversationQuestions: [ClarificationQuestion] {
        if case .clarifying(let questions, _) = phase { return questions }
        return []
    }

    public var currentQuestion: ClarificationQuestion? {
        let questions = conversationQuestions
        guard conversationIndex < questions.count else { return nil }
        return questions[conversationIndex]
    }

    /// Begin the conversation: ask the first question aloud.
    ///
    /// Idempotent per question — the screen calls this on appear, and a re-render must
    /// not make Puffley ask twice.
    public func beginConversation() async {
        guard case .clarifying = phase, !isTypingInstead else { return }
        await ask()
    }

    /// Read the current question aloud, then start listening.
    ///
    /// Speech failure is not conversation failure: if the voice does not arrive, the
    /// question is already on screen and the turn moves to `listening` anyway. That is
    /// the difference between an enhancement and a dependency.
    private func ask() async {
        guard let question = currentQuestion else { return await finishConversation() }
        turn = .asking
        try? await speaker.speak(question.question)
        guard case .clarifying = phase, !isTypingInstead else { return }
        turn = .listening(isRecording: false)
    }

    /// The clinician starts answering. Reuses the consultation's own recorder.
    public func startAnswering() async {
        guard case .clarifying = phase, case .listening(false) = turn,
              let question = currentQuestion else { return }
        // If Puffley is still talking, the clinician talking over it ends the sentence
        // — the same courtesy a person would extend.
        await speaker.stop()
        await beginDictating(questionID: question.id)
        guard dictatingQuestionID != nil else { return }   // a mic failure set its own message
        turn = .listening(isRecording: true)
    }

    /// The clinician has finished speaking: transcribe, echo back, and move on.
    public func finishAnswering() async {
        guard case .listening(true) = turn, let question = currentQuestion else { return }
        turn = .hearing
        let spoken = await finishDictating()

        guard case .clarifying = phase, !isTypingInstead else { return }
        guard let spoken, !spoken.trimmed.isEmpty else {
            // Nothing usable. Stay on this question rather than advancing with a blank
            // answer — `dictationError` already says what happened.
            turn = .listening(isRecording: false)
            return
        }

        heardAnswer = spoken
        spokenAnswers.append(ClarificationAnswer(questionId: question.id, answer: spoken))

        // The confirmation is composed here, deterministically, from the clinician's
        // own transcribed words. It is never model output: echoing back what was heard
        // is the whole point, and a model rephrasing it could confirm something
        // subtly different from what was said.
        let confirmation = ConversationCopy.confirmation(spoken)
        turn = .confirming(confirmation)
        try? await speaker.speak(confirmation)

        guard case .clarifying = phase, !isTypingInstead else { return }
        await advance()
    }

    /// Skip the current question and move to the next. Always available: a question the
    /// clinician does not want to answer must never be a wall.
    public func skipCurrentQuestion() async {
        guard case .clarifying = phase else { return }
        await speaker.stop()
        cancelDictating()
        await advance()
    }

    private func advance() async {
        heardAnswer = nil
        conversationIndex += 1
        if currentQuestion == nil {
            await finishConversation()
        } else {
            await ask()
        }
    }

    /// Every question dealt with — hand the answers to the extractor and go to review.
    ///
    /// Answers gathered by voice go through exactly the same path a typed answer does
    /// (`answer(_:)` → re-extraction → grounding), so nothing about the conversation
    /// changes what may reach the draft.
    private func finishConversation() async {
        guard case .clarifying(_, let origin) = phase else { return }
        await speaker.stop()
        turn = .done

        // A pace answer completes a draft that is already finished; it is written
        // straight in. Sending it back through the extractor would re-read a settled
        // consultation for the sake of one number.
        if origin == .taperPace {
            // `spoken:` earns the retry — a transcription that missed is Puffley's
            // failure to hear, not the clinician's failure to answer.
            applyTaperPace(spokenAnswers.first?.answer ?? "", spoken: true)
            return
        }

        if spokenAnswers.isEmpty {
            skipClarification()
        } else {
            answer(spokenAnswers)
        }
    }

    /// Abandon the spoken conversation for the written form. The questions and any
    /// answers already given are kept — this changes how they are answered, not what
    /// was asked.
    public func typeInstead() async {
        await speaker.stop()
        cancelDictating()
        isTypingInstead = true
    }

    /// The written fallback's submit path. Identical to the old typed flow.
    public func answerByTyping(_ answers: [ClarificationAnswer]) {
        answer(answers)
    }

    enum ConversationCopy {
        /// "Got it — four weeks." Puffley's own words wrapped around the clinician's,
        /// so what is confirmed is verifiably what was said.
        static func confirmation(_ answer: String) -> String {
            let trimmed = answer.trimmed
            // A long answer is echoed as an acknowledgement rather than read back in
            // full: repeating thirty seconds of speech is not a confirmation, it is a
            // delay, and the text is on screen to be read.
            guard trimmed.count <= 60 else { return "Got that, thanks." }
            let withoutTrailingStop = trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed
            return "Got it — \(withoutTrailingStop)."
        }
    }

    private enum Copy {
        static let nothingHeard = "Puffley didn't catch that. Try again, or type your answer."
    }

    // MARK: - Clarification

    public func answer(_ answers: [ClarificationAnswer]) {
        guard case .clarifying(_, let origin) = phase else { return }
        // The pace question completes a draft that is already finished — written
        // straight in rather than sent back for a second extraction. This is the tapped
        // and typed path; `finishConversation` handles the spoken one the same way.
        guard origin == .model else {
            applyTaperPace(answers.first?.answer ?? "")
            return
        }
        self.answers = answers
        phase = .reExtracting
        work = Task { await self.runExtraction() }
    }

    /// Skip the questions and go straight to the draft. Always available: a question
    /// the clinician does not want to answer must never be a wall, and the review
    /// screen can express anything the question could have.
    public func skipClarification() {
        guard case .clarifying(_, let origin) = phase else { return }
        // Skipping the pace question leaves the rate unset — onboarding's own default
        // then applies, exactly as for a consultation that never mentioned one. There
        // is nothing to re-extract: the draft behind this question is complete.
        guard origin == .model else {
            // Skipping is a decision, not a mishearing: no retry, and the counter is
            // cleared so a later question starts fresh.
            paceAttempts = 0
            phase = .review
            return
        }
        answers = []
        phase = .reExtracting
        work = Task { await self.runExtraction() }
    }

    // MARK: - Writing the plan by hand

    /// Start an empty draft. The escape hatch from every failure, and the path when a
    /// clinician would rather not record at all — the review screen is a perfectly good
    /// plan editor with nothing extracted into it.
    public func startBlankDraft() {
        let empty = ConsultationTranscript(turns: [], durationSeconds: 0)
        transcript = empty
        droppedItems = []
        draft = ConsultationDraft(
            patientFirstName: patientFirstName,
            clinicianDisplayName: clinicianName,
            goal: .init(text: "", isClinicianAuthored: true),
            transcript: empty
        )
        phase = .review
    }

    // MARK: - Editing

    /// Change the draft. The single write path, so every edit goes through one place.
    public func update(_ mutate: (inout ConsultationDraft) -> Void) {
        guard var current = draft else { return }
        mutate(&current)
        draft = current
    }

    /// Exchange the clinician and the patient throughout the consultation.
    ///
    /// Diarisation decides which voice is the clinician by who spoke first
    /// (`mapSpeakers`), which is a guess. This is the correction for a wrong one, and
    /// it is a single global action by design — see `ConsultationDraft.swappingSpeakers`
    /// for why per-quote reassignment is not offered.
    ///
    /// **Both copies of the transcript move.** This state holds one for the transcript
    /// sheet and the draft holds the one every citation is checked against; if only the
    /// draft's were swapped, the sheet would show the old split and the two would
    /// disagree about the same recording.
    ///
    /// Only available while reviewing. Past that point the patient has been shown a
    /// specific document, and silently re-attributing what they verified would make
    /// their confirmation about something they never saw.
    public func swapSpeakers() {
        guard phase == .review, let current = draft, current.canSwapSpeakers else { return }
        let swapped = current.swappingSpeakers()
        // Re-grounded rather than assumed: the swap is only correct if every citation
        // still matches its turn afterwards, and this is the same check a live draft
        // passes. An item that somehow failed would be dropped and reported, not shown.
        let report = ConsultationGrounding.ground(swapped)
        draft = report.draft
        droppedItems = report.dropped
        transcript = swapped.transcript
    }

    // MARK: - The authority gates

    /// Move from the draft to showing the patient. Requires a goal and a clinician
    /// name — the two things without which there is nothing to show and no one to
    /// attribute it to.
    public func presentToPatient() {
        guard phase == .review, let draft, draft.isApprovable else { return }
        guard !clinicianName.trimmed.isEmpty else { return }
        patientVerified = false
        phase = .patientVerification
    }

    /// The patient confirms this matches what they meant.
    ///
    /// **Only ever called from a tap by the patient.** It is a separate gate from the
    /// clinician's because they attest to different things: the patient to whether
    /// this is what they agreed, the clinician to whether this is care they will
    /// stand behind. Collapsing them would make one person answer for both.
    public func patientConfirms() {
        guard phase == .patientVerification else { return }
        patientVerified = true
        phase = .clinicianApproval
    }

    /// The patient says something is wrong. Straight back to the draft with the
    /// verification cleared — a plan they have queried cannot carry their confirmation.
    public func patientRaisesConcern() {
        guard phase == .patientVerification else { return }
        patientVerified = false
        phase = .review
    }

    public func backToReview() {
        switch phase {
        case .patientVerification, .clinicianApproval:
            patientVerified = false
            phase = .review
        default:
            break
        }
    }

    /// The clinician approves. **This is the only place a draft becomes a plan.**
    ///
    /// The patient's verification is required, not merely recorded: the whole design
    /// says a plan is something two people agreed, and an approval that could proceed
    /// without it would make the patient step decoration.
    /// Write the clinician's numbers into the taper the app actually runs on.
    ///
    /// Deliberately **not** inside the `do` above. A plan that is already written and
    /// consented to must not be un-issued because the taper write failed — the patient
    /// would be sent back to a failure screen for a plan that is, in fact, in force. A
    /// failure here leaves the app running its previous taper, which is the same state it
    /// was in a moment ago and is survivable; the plan itself is unaffected.
    ///
    /// A plan with no numbers changes nothing, which is why this is a no-op rather than a
    /// default: the clinician who discussed only triggers did not ask for a new baseline.
    private func activateTaper(from plan: ContinuityPlan, now: Date) {
        guard let onboardingStore else { return }
        // `loadPlan()` is nil until onboarding completed, which is exactly the case where
        // there is nothing to preserve — the activation reads that as "use the defaults"
        // rather than as an error.
        let existing = try? onboardingStore.loadPlan()
        guard let taperPlan = ContinuityTaperActivation.plan(
                from: plan, existing: existing, now: now),
              let (baseline, pace) = ContinuityTaperActivation.baselineAndPace(
                from: plan, existingRate: existing?.weeklyReductionRate)
        else { return }
        try? onboardingStore.save(plan: taperPlan, baseline: baseline, pace: pace)
        // A clinician-issued taper means the app has a plan to run, so onboarding must
        // read as done — otherwise `loadPlan()` keeps returning nil and the write above
        // has no effect on anything that reads it.
        try? onboardingStore.markComplete()
    }

    public func clinicianApproves(now: Date = Date()) {
        guard phase == .clinicianApproval, patientVerified, let draft else { return }
        do {
            let plan = try ContinuityPlanRendering.render(draft, issuedAt: now)
            let code = try ContinuityPlanRendering.code(for: plan)
            // The consultation ran on the patient's phone, so the plan's destination is
            // this device: approval activates it here rather than emitting a code for
            // the phone to somehow scan from itself.
            //
            // This does not bypass consent — it is the one path where consent is not in
            // doubt. An imported plan asks `PendingPlanConsentSheet` because a link can
            // be sent by anyone and nothing attests to who issued it; this plan just
            // passed two explicit human gates on this device (`PatientVerificationView`,
            // then `ClinicianApprovalView`), which is the attestation the QR route can
            // only hope for.
            //
            // A write that fails must never read as an issued plan, so a throw here
            // reaches the failure screen with the draft intact rather than showing a
            // handoff for a plan that is not actually in force.
            try planStore.replace(with: plan)
            planActivatedOnThisDevice = true
            goalStore?.save(RecoveryGoalDerivation.goal(from: plan))
            activateTaper(from: plan, now: now)
            phase = .handoff(plan, code: code)
        } catch let error as ContinuityPlanRendering.RenderError {
            phase = .failed(error.message)
        } catch let error as ContinuityPlanError {
            phase = .failed(error.diagnostic)
        } catch {
            phase = .failed("This plan couldn't be issued. Check the details and try again.")
        }
    }

    /// Recover from a failure without losing the consultation. Lands on the draft when
    /// there is one, and on consent when there is not.
    public func recover() {
        guard case .failed = phase else { return }
        phase = draft == nil ? .consent : .review
    }

    #if DEBUG
    /// Drop the session straight into a given step, for previews, UI tests and
    /// screenshots.
    ///
    /// DEBUG-only, and deliberately the *only* way to set `phase` from outside: the
    /// authority gates above stay the single route a real consultation can take, so
    /// a demo affordance can never become a way to reach approval without passing
    /// through it. The draft it seeds is put through the same `ConsultationGrounding`
    /// pass as a live one, so a fixture that could not survive the app's own check
    /// would fail here rather than quietly rendering.
    public func seed(_ phase: Phase, draft seeded: ConsultationDraft?, patientVerified: Bool = false) {
        if let seeded {
            let report = ConsultationGrounding.ground(seeded)
            draft = report.draft
            droppedItems = report.dropped
            transcript = seeded.transcript
            clinicianName = seeded.clinicianDisplayName
            patientFirstName = seeded.patientFirstName
        }
        self.patientVerified = patientVerified
        self.phase = phase
    }

    /// Put a transcript in place without going near the microphone.
    public func setTranscriptForTest(_ transcript: ConsultationTranscript) {
        self.transcript = transcript
    }

    /// Run the extraction step directly. The real entry point starts at the mic, which
    /// a unit test has no business touching — this exercises everything after it,
    /// including the on-device grounding pass and the clarification rules.
    public func extractForTest() async {
        await runExtraction()
    }

    /// Put a spoken answer in place without a microphone or a network round trip.
    /// Paired with `finishConversationForTest` this exercises the *spoken* path, which
    /// behaves differently from the typed one: a transcription that missed earns a
    /// retry, where a typed answer is taken as deliberate.
    public func recordSpokenAnswerForTest(_ text: String) {
        spokenAnswers = [ClarificationAnswer(questionId: Self.paceQuestionID, answer: text)]
    }

    public func finishConversationForTest() async {
        await finishConversation()
    }

    // MARK: - Forcing the interview for a demo

    /// `-forceClarification`: ask aloud about whatever Claude was unsure of.
    ///
    /// The extraction prompt's strong default is silence — "every question costs a
    /// clinician time they do not have" — so on a clear consultation the spoken
    /// interview correctly never runs. That is right in a clinic and useless in a
    /// recording, where the interview is one of the strongest things to show.
    ///
    /// **This does not invent a question.** It asks about the doubts Claude already
    /// reported in `uncertainties`, which the review screen otherwise shows silently
    /// under "Puffley wasn't sure about". So the demo shows a real uncertainty being
    /// resolved out loud, not a scripted prompt — and if Claude had no doubts, nothing
    /// is forced, because there would be nothing honest to ask.
    ///
    /// DEBUG-only in its entirety: a Release build contains neither the flag nor this
    /// code, so no shipped path can reach it.
    static var forcesClarification: Bool {
        ProcessInfo.processInfo.arguments.contains("-forceClarification")
    }

    /// Turn the current draft's uncertainties into spoken questions, if asked to.
    ///
    /// Called after `apply(_:)`, which has already landed on `.review` with the draft
    /// in place — so skipping every question returns to a populated review screen
    /// rather than a blank one.
    func forceClarificationIfRequested() {
        guard Self.forcesClarification, !hasAskedForClarification,
              let draft, !draft.uncertainties.isEmpty else { return }

        // Two at most, matching the server's own cap on a real clarification.
        let questions = draft.uncertainties.prefix(2).enumerated().map { index, uncertainty in
            ClarificationQuestion(
                id: "forced-\(index)",
                question: DemoCopy.question,
                // The uncertainty IS the reason, in Claude's own words. Putting it in
                // `why` is what keeps the screen honest: the clinician sees exactly
                // what was unclear, not a paraphrase.
                why: uncertainty,
                // No options: this is answered by speaking, which is the point.
                options: [])
        }
        beginClarificationConversation(Array(questions))
    }

    private enum DemoCopy {
        /// Deliberately generic. The specific doubt is shown underneath in Claude's own
        /// words, so a question that tried to restate it would risk saying something
        /// Claude did not.
        static let question = "Can you tell me a bit more about that?"
    }
    #endif
}

