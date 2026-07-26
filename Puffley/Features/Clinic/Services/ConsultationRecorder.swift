import AVFoundation
import Foundation

/// Recording the consultation.
///
/// ## Why `AVAudioRecorder` and not `AVAudioEngine`
///
/// This app shipped dictation on `AVAudioEngine` once and removed it (`185b98b`): it
/// died with a signal-level abort on the audio render thread, after the session, tap
/// and engine had all set up cleanly. Not an Objective-C exception, so it could not be
/// caught and failed hard rather than soft.
///
/// `AVAudioRecorder` writes to a file and never exposes a render thread, so that whole
/// class of failure is out of reach. It also happens to be the right tool: a
/// consultation is a recording, and the transcription needs the complete file anyway.
/// Live transcription is achieved by transcribing the file as it grows
/// (`LiveTranscriptionCoordinator`) rather than by streaming buffers.
///
/// ## Consent
///
/// Nothing here touches the microphone until `start` is called, and the only caller is
/// the screen behind the consent gate. The recorder has no "prepare" step that would
/// warm up the mic before a patient has agreed.
@MainActor
@Observable
public final class ConsultationRecorder: NSObject {

    public enum State: Equatable {
        case idle
        case recording
        case paused
        case finished(URL)
        case failed(RecorderError)
    }

    public private(set) var state: State = .idle
    /// Seconds recorded. Drives the timer and the "long consultation" hint.
    public private(set) var elapsed: TimeInterval = 0
    /// Recent input levels, newest last, normalised 0…1. Feeds the waveform, which is
    /// the one thing that tells someone the microphone is genuinely live — a static
    /// "Recording" label proves nothing.
    public private(set) var levels: [Double] = []

    /// How many bars the waveform keeps. Enough to fill the width at the sample rate
    /// below without unbounded growth over a long consultation.
    static let levelWindow = 48
    private static let sampleInterval: TimeInterval = 0.05

    private var recorder: AVAudioRecorder?
    private var ticker: Timer?
    private var fileURL: URL?

    public enum RecorderError: Error, Equatable {
        case microphoneDenied
        case couldNotStart
        case nothingRecorded

        public var message: String {
            switch self {
            case .microphoneDenied:
                return "Puffley needs the microphone to record this consultation. You can turn it on in Settings, or write the plan by hand instead."
            case .couldNotStart:
                return "The recording couldn't start. Check nothing else is using the microphone, then try again."
            case .nothingRecorded:
                return "Nothing was recorded. Check the microphone isn't muted and try again."
            }
        }
    }

    // MARK: - Permission

    /// Ask for the microphone. Separate from `start` so the consent screen can request
    /// it at the moment the clinician taps, with the reason already on screen — an
    /// iOS prompt that appears before the person knows why is one they decline.
    public static func requestMicrophone() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    public static var microphoneGranted: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    // MARK: - Recording

    @discardableResult
    public func start() -> Bool {
        guard state == .idle else { return false }
        guard Self.microphoneGranted else {
            state = .failed(.microphoneDenied)
            return false
        }

        do {
            let session = AVAudioSession.sharedInstance()
            // `.record` with `.default` rather than `.measurement`: measurement mode
            // disables the input processing that makes two people across a desk
            // intelligible, and intelligibility is what the transcript is made of.
            try session.setCategory(.record, mode: .default, options: [.allowBluetooth])
            try session.setActive(true, options: [])

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("consultation-\(UUID().uuidString).m4a")
            // AAC at 32 kHz mono: speech-shaped, and small enough that a 20-minute
            // consultation is a few megabytes rather than a few hundred. Scribe's
            // accuracy does not improve above this for speech.
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 32_000.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 48_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else {
                state = .failed(.couldNotStart)
                return false
            }
            self.recorder = recorder
            self.fileURL = url
            state = .recording
            startTicking()
            return true
        } catch {
            state = .failed(.couldNotStart)
            return false
        }
    }

    public func pause() {
        guard state == .recording, let recorder else { return }
        recorder.pause()
        stopTicking()
        state = .paused
    }

    public func resume() {
        guard state == .paused, let recorder, recorder.record() else { return }
        state = .recording
        startTicking()
    }

    /// Stop and hand back the finished file.
    ///
    /// Returns `nil` when there is nothing usable — a recording of well under a second
    /// is a mis-tap, and sending it for transcription would spend a clinician's time
    /// to be told there was no speech.
    @discardableResult
    public func stop() -> URL? {
        guard let recorder, state == .recording || state == .paused else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        stopTicking()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        self.recorder = nil

        guard let url = fileURL, duration >= 1.0 else {
            state = .failed(.nothingRecorded)
            return nil
        }
        state = .finished(url)
        return url
    }

    /// Abandon the recording and delete the audio.
    ///
    /// The file is removed here rather than left for the OS to reap: a clinician who
    /// cancels has decided this consultation should not have been recorded, and the
    /// audio should stop existing at that moment.
    public func cancel() {
        recorder?.stop()
        stopTicking()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        recorder = nil
        discardAudio()
        elapsed = 0
        levels = []
        state = .idle
    }

    /// Delete the recording once it is no longer needed. Called after transcription:
    /// the transcript is what the plan is built from, and keeping the audio would mean
    /// holding a recording of a patient for no further purpose.
    public func discardAudio() {
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
    }

    // MARK: - Metering

    private func startTicking() {
        stopTicking()
        let timer = Timer(timeInterval: Self.sampleInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // `.common` so the waveform keeps moving while a scroll view is being dragged.
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        guard let recorder, recorder.isRecording else { return }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        levels.append(Self.normalise(recorder.averagePower(forChannel: 0)))
        if levels.count > Self.levelWindow { levels.removeFirst(levels.count - Self.levelWindow) }
    }

    /// dBFS to a 0…1 bar height.
    ///
    /// The floor is -50 dB rather than the -160 the API can report: everything below
    /// about -50 is room tone, and mapping the full range linearly would render speech
    /// as an almost-flat line. Squaring the result expands the quiet end, which is
    /// where conversational speech sits.
    static func normalise(_ decibels: Float) -> Double {
        let floor: Float = -50
        guard decibels.isFinite else { return 0 }
        let clamped = max(floor, min(0, decibels))
        let linear = Double((clamped - floor) / -floor)
        return linear * linear
    }
}

extension ConsultationRecorder: AVAudioRecorderDelegate {
    /// An encoding failure mid-recording. Surfaced rather than swallowed: a clinician
    /// must not reach the end of a consultation and only then discover it was not
    /// being captured.
    public nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in
            self.stopTicking()
            self.state = .failed(.couldNotStart)
        }
    }

    /// An interruption iOS could not resume from — a phone call, usually. The audio up
    /// to that point is still on disk and still worth transcribing, so this is not
    /// treated as a failure.
    public nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            guard case .recording = self.state else { return }
            self.stopTicking()
            if flag, let url = self.fileURL, recorder.currentTime >= 1.0 {
                self.state = .finished(url)
            } else {
                self.state = .failed(.nothingRecorded)
            }
        }
    }
}
