import Foundation

/// The Claude-backed understanding provider (craving-understanding contract §5).
/// Posts the words + facts to the proxy's `/v1/understand`, RE-VALIDATES the reply
/// in-app (defence in depth), and — on ANY failure (network, decode, validation,
/// non-200) — falls back to the deterministic on-device provider. This is what
/// makes Claude essential yet never a dependency: remove it (or the network) and
/// the flow still works, just with coarser understanding.
public struct ClaudeUnderstandingProvider: UnderstandingProvider {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession
    private let fallback: UnderstandingProvider
    private let clinicalQuestions: ClinicalQuestionStore

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil,
                fallback: UnderstandingProvider = OnDeviceUnderstandingProvider(),
                clinicalQuestions: ClinicalQuestionStore = DefaultClinicalQuestionStore.shared) {
        self.baseURL = baseURL
        self.secret = secret
        self.fallback = fallback
        self.clinicalQuestions = clinicalQuestions
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    public func understand(text: String, context: UnderstandingContext) async -> UnderstandingResult {
        // Local crisis net as defence in depth (the caller screens first, too).
        if CrisisScreener.isCrisis(text) {
            return UnderstandingResult(message: "", trigger: .unknown, confidence: .low,
                                       source: .onDevice, safetyFlag: .crisis)
        }
        // The medication boundary is answered here, on-device, and the words are
        // never sent: there is nothing for a model to add to a refusal, and the
        // boundary must read the same whether or not the proxy is reachable.
        if MedicationScreener.isClinicalQuestion(text) {
            return MedicationBoundary.result(for: text, store: clinicalQuestions)
        }
        let req = UnderstandingRequest(userText: text, context: context)
        do {
            var request = URLRequest(url: baseURL.appendingPathComponent("v1/understand"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
            request.httpBody = try JSONEncoder().encode(req)

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(UnderstandingResponse.self, from: data)
            switch UnderstandingValidator.validate(decoded, against: req) {
            case .success(let valid):
                return UnderstandingResult(message: valid.message, trigger: valid.trigger,
                                           confidence: valid.triggerConfidence,
                                           source: .claude, safetyFlag: valid.safetyFlag)
            case .failure:
                return await fallback.understand(text: text, context: context)
            }
        } catch {
            return await fallback.understand(text: text, context: context)
        }
    }
}
