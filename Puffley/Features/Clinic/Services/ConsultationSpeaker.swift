import AVFoundation
import Foundation

/// Puffley's voice for the clarification conversation.
///
/// **Speech is an enhancement, never a dependency.** Every method here can fail
/// silently and the conversation still works: the question is on screen in text, and
/// the clinician can answer or type regardless. A consultation must never be blocked
/// because a voice did not arrive.
///
/// The audio comes from the proxy (`/v1/consult/speak`), which is the only place with
/// the ElevenLabs key and which refuses anything that is not a short, denylist-clean
/// sentence. This type does not decide *what* may be said — it plays what it is given.
public protocol ConsultationSpeaking: Sendable {
    /// Speak the line, returning when it has finished playing. Throws if the audio
    /// could not be fetched or played; callers treat that as "carry on silently".
    func speak(_ text: String) async throws
    /// Stop immediately. Called when the clinician starts talking over Puffley, or
    /// leaves the screen.
    func stop() async
}

public enum ConsultationSpeechError: Error, Equatable {
    case unavailable
    case playbackFailed
}

/// The real speaker: fetch synthesised audio from the proxy, play it, and wait.
public actor HTTPConsultationSpeaker: ConsultationSpeaking {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession
    private var player: AVAudioPlayer?
    /// Resumed when playback finishes or is stopped, so `speak` can await the end of
    /// the sentence without polling.
    private var finished: CheckedContinuation<Void, Never>?
    private var delegate: PlaybackDelegate?

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession = .shared) {
        self.baseURL = baseURL
        self.secret = secret
        self.session = session
    }

    public func speak(_ text: String) async throws {
        await stop()

        var request = URLRequest(url: baseURL.appendingPathComponent("v1/consult/speak"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(["text": text])
        // Shorter than the proxy's own budget: a question that has not started within
        // this long is one the clinician has already read off the screen.
        request.timeoutInterval = 20

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
            throw ConsultationSpeechError.unavailable
        }

        // `.playback` so Puffley is audible even with the ring switch silenced — a
        // clinician holding a phone in a consulting room has no reason to expect a
        // silent switch to mute the thing they just asked to speak. The recorder sets
        // its own category when it starts, so the two never fight over the session.
        // The category and activation are checked rather than best-effort, because the
        // recorder deactivates this same shared session when it stops. Playing into a
        // deactivated session can appear to start and then never complete, which is the
        // root cause of the stall this method used to produce on the second question —
        // the first one worked only because the recorder had not run yet.
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try audioSession.setActive(true, options: [])
        } catch {
            // Route unavailable (a call, another app holding exclusive audio). The
            // question is already on screen, so this is a missing enhancement rather
            // than a broken conversation — and it must be reported, not waited on.
            throw ConsultationSpeechError.playbackFailed
        }

        let newPlayer: AVAudioPlayer
        do {
            newPlayer = try AVAudioPlayer(data: data)
        } catch {
            throw ConsultationSpeechError.playbackFailed
        }

        // The delegate signals completion by resuming the stored continuation. It is
        // handed a plain `@Sendable` closure that hops back onto this actor, rather
        // than capturing `self` directly — an Obj-C delegate callback arrives on an
        // arbitrary thread, and touching actor state from there is the data race the
        // compiler is right to reject.
        let delegate = PlaybackDelegate { [weak self] in
            guard let self else { return }
            Task { await self.playbackDidFinish() }
        }
        newPlayer.delegate = delegate
        player = newPlayer
        self.delegate = delegate

        guard newPlayer.play() else {
            player = nil
            self.delegate = nil
            throw ConsultationSpeechError.playbackFailed
        }

        // Wait for the end of the sentence, but never longer than the audio can possibly
        // last. `play()` returning true is not a promise that the completion delegate
        // will ever fire: the recorder leaves the shared `AVAudioSession` deactivated
        // when it stops, and playing into that state can start silently and finish
        // nothing. That stranded the second clarification question on "Puffley is
        // asking…" forever — the first question worked because the recorder had not run
        // yet, which is exactly why it looked like a mystery.
        //
        // The screen is not blocked on this in principle (the question is already
        // visible and answerable), but the turn only advances to `.listening` after this
        // returns, so a continuation that never resumes is a dead conversation.
        //
        // A generous ceiling: real questions are a few seconds, and the guard exists to
        // break a hang, not to cut speech short.
        let ceiling = newPlayer.duration > 0 ? newPlayer.duration + 2 : 20

        // A watchdog that resumes the same continuation the delegate would. Both paths go
        // through `playbackDidFinish()`, which is idempotent (it nils `finished` before
        // returning), so whichever arrives first wins and the second is a no-op. Keeping
        // the continuation on the actor — rather than handing it to a child task —
        // is what Swift 6 requires here, and it is also simpler.
        let watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(ceiling * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.playbackDidFinish()
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            finished = continuation
        }
        watchdog.cancel()
    }

    public func stop() async {
        player?.stop()
        player = nil
        delegate = nil
        // Resume any waiter so a caller awaiting `speak` is never stranded by a stop.
        finished?.resume()
        finished = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func playbackDidFinish() {
        player = nil
        delegate = nil
        finished?.resume()
        finished = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

/// `AVAudioPlayerDelegate` is an Objective-C protocol needing an `NSObject`, which an
/// actor cannot be — so the callback is bridged through this small box.
private final class PlaybackDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    private let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onFinish()
    }
}

/// Says nothing, instantly. The default in tests and previews, and the honest
/// behaviour when speech is switched off: the conversation is driven by the written
/// question either way.
public struct SilentConsultationSpeaker: ConsultationSpeaking {
    public init() {}
    public func speak(_ text: String) async throws {}
    public func stop() async {}
}
