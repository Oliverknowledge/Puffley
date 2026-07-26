import Foundation

/// Talking to the proxy for transcription and extraction.
///
/// Same shape as every other client in the app (`AgentProposalClient`,
/// `HTTPStrategyClient`): base URL and secret from `ClaudeProxyConfig`, an injectable
/// `URLSession` for tests, typed errors, and — the part that matters —
/// **re-validation on the device after the server has already validated.** The server
/// is the first grounding gate; `ConsultationGrounding` is the second, and it runs
/// against the transcript this device holds rather than the one the server was told
/// about.
public protocol ConsultationTranscribing: Sendable {
    func transcribe(audio: URL) async throws -> TranscriptionResult
}

public protocol ConsultationExtracting: Sendable {
    func extract(transcript: ConsultationTranscript,
                 patientFirstName: String,
                 answers: [ClarificationAnswer]) async throws -> ExtractionOutcome
}

/// A transcript plus what the transcriber thought of its own speaker split.
public struct TranscriptionResult: Sendable, Equatable {
    public let transcript: ConsultationTranscript
    /// `low` when one voice barely spoke, which is where diarisation most often
    /// merges two people. The recording screen uses this to decide how loudly to
    /// offer the "swap speakers" control.
    public let speakerConfidence: SpeakerConfidence

    public init(transcript: ConsultationTranscript, speakerConfidence: SpeakerConfidence) {
        self.transcript = transcript
        self.speakerConfidence = speakerConfidence
    }

    public enum SpeakerConfidence: String, Sendable, Equatable {
        case low, high
    }
}

/// What the extractor came back with: either it needs to ask, or it has a draft.
public enum ExtractionOutcome: Sendable, Equatable {
    case needsClarification([ClarificationQuestion])
    case draft(ConsultationDraft)
}

/// One question the extractor genuinely needs answered.
public struct ClarificationQuestion: Sendable, Equatable, Identifiable {
    public let id: String
    /// One plain sentence, addressed to the clinician.
    public let question: String
    /// What in the consultation left this open. Shown underneath, because a question
    /// whose reason is visible is one a clinician can judge rather than just obey.
    public let why: String
    /// Likely answers, tappable. Empty means this needs typing.
    public let options: [String]

    public init(id: String, question: String, why: String, options: [String] = []) {
        self.id = id
        self.question = question
        self.why = why
        self.options = options
    }
}

public struct ClarificationAnswer: Sendable, Equatable, Codable {
    public let questionId: String
    public let answer: String

    public init(questionId: String, answer: String) {
        self.questionId = questionId
        self.answer = answer
    }
}

public enum ConsultationClientError: Error, Equatable {
    case timeout
    case cancelled
    case network
    case http(Int)
    case decoding
    /// The server refused the model's output, or this device did. Carries the reason
    /// so the clinician is told what failed rather than that "something" did.
    case rejected(String)
    case noSpeech
    case transcriptionUnavailable

    /// What the clinician reads. Every case ends in something they can do.
    public var message: String {
        switch self {
        case .timeout:
            return "That took longer than expected. The consultation is still recorded — try again."
        case .cancelled:
            return "Cancelled."
        case .network:
            return "Puffley couldn't reach the transcription service. Check the connection and try again."
        case .http(let code):
            return "The service returned an error (\(code)). The consultation is still recorded — try again."
        case .decoding:
            return "Puffley couldn't read the response. The consultation is still recorded — try again."
        case .rejected(let reason):
            return "Puffley wouldn't accept that draft: \(reason). Nothing has been saved — you can write the plan by hand."
        case .noSpeech:
            return "No speech was found in the recording. Check the microphone wasn't covered and record again."
        case .transcriptionUnavailable:
            return "Transcription isn't set up on this server. You can still write the plan by hand."
        }
    }
}

// MARK: - HTTP

public struct HTTPConsultationClient: ConsultationTranscribing, ConsultationExtracting {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil) {
        self.baseURL = baseURL
        self.secret = secret
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            // Far longer than the app's usual 20s. Transcribing and extracting a real
            // consultation is minutes of audio and an extended reasoning pass; timing
            // out mid-appointment and losing it would be much worse than waiting.
            config.timeoutIntervalForRequest = 240
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: Transcription

    public func transcribe(audio: URL) async throws -> TranscriptionResult {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/consult/transcribe"))
        request.httpMethod = "POST"
        request.setValue("audio/m4a", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }

        let data: Data
        let response: URLResponse
        do {
            // `upload(fromFile:)` streams from disk rather than loading the whole
            // recording into memory — a long consultation is tens of megabytes.
            (data, response) = try await session.upload(for: request, fromFile: audio)
        } catch let error as URLError {
            throw mapped(error)
        } catch {
            throw ConsultationClientError.network
        }
        try check(response, data)

        let wire: TranscriptWire
        do { wire = try JSONDecoder().decode(TranscriptWire.self, from: data) }
        catch { throw ConsultationClientError.decoding }

        let turns = wire.turns.map {
            ConsultationTranscript.Turn(id: $0.id,
                                        speaker: ConsultationTranscript.Speaker(rawValue: $0.speaker) ?? .unknown,
                                        text: $0.text,
                                        startSeconds: $0.startSeconds,
                                        endSeconds: $0.endSeconds)
        }
        guard !turns.isEmpty else { throw ConsultationClientError.noSpeech }
        return TranscriptionResult(
            transcript: ConsultationTranscript(turns: turns, durationSeconds: wire.durationSeconds),
            speakerConfidence: TranscriptionResult.SpeakerConfidence(rawValue: wire.speakerConfidence) ?? .low
        )
    }

    // MARK: Extraction

    public func extract(transcript: ConsultationTranscript,
                        patientFirstName: String,
                        answers: [ClarificationAnswer] = []) async throws -> ExtractionOutcome {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/consult/extract"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(
            ExtractPacket(today: Self.today(), patientFirstName: patientFirstName,
                          transcript: .init(transcript), answers: answers)
        )

        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let error as URLError { throw mapped(error) }
        catch { throw ConsultationClientError.network }
        try check(response, data)

        let wire: ExtractWire
        do { wire = try JSONDecoder().decode(ExtractWire.self, from: data) }
        catch { throw ConsultationClientError.decoding }

        if wire.status == "needsClarification" {
            let questions = (wire.questions ?? []).map {
                ClarificationQuestion(id: $0.id, question: $0.question, why: $0.why, options: $0.options)
            }
            guard !questions.isEmpty else { throw ConsultationClientError.decoding }
            return .needsClarification(questions)
        }
        return .draft(try wire.draft(transcript: transcript, patientFirstName: patientFirstName))
    }

    // MARK: Plumbing

    private func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ConsultationClientError.network }
        guard http.statusCode == 200 else {
            // The proxy reports a refusal as `{"error": …}`. Surfacing that verbatim is
            // what lets a clinician see *which* quote failed rather than being told
            // the request did.
            if let error = try? JSONDecoder().decode(ErrorWire.self, from: data) {
                if error.error.contains("ELEVENLABS") { throw ConsultationClientError.transcriptionUnavailable }
                if error.error.contains("no speech") { throw ConsultationClientError.noSpeech }
                if error.error.hasPrefix("rejected:") {
                    throw ConsultationClientError.rejected(String(error.error.dropFirst("rejected:".count)).trimmed)
                }
            }
            throw ConsultationClientError.http(http.statusCode)
        }
    }

    private func mapped(_ error: URLError) -> ConsultationClientError {
        switch error.code {
        case .timedOut:   return .timeout
        case .cancelled:  return .cancelled
        default:          return .network
        }
    }

    static func today(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

