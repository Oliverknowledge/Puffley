import SwiftUI

/// The consultation, being recorded.
///
/// **This screen's job is to be ignorable.** A consultation is a conversation between
/// two people; anything that asks for attention here takes it from the patient. So
/// there is no live transcript scrolling past, no interim AI commentary, no
/// suggestions — just enough to confirm it is working and one control to stop it.
/// Puffley never interrupts, and the strongest way to build that is to give it nothing
/// to interrupt with.
struct RecordingView: View {
    @Bindable var state: ClinicSessionState
    var onCancel: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var confirmingCancel = false

    var body: some View {
        ZStack {
            // The one place this feature uses an atmospheric background: a
            // consultation is the emotionally-loaded surface here, and a flat canvas
            // would make a recording room feel like a form.
            AtmosphericBackground(.clear, drifts: !reduceMotion).ignoresSafeArea()
            VStack(spacing: Space.s6) {
                Spacer()
                status
                waveform
                elapsed
                Spacer()
                controls
            }
            .padding(.horizontal, Space.s5)
            .padding(.bottom, Space.s6)
            .pageEntrance(appeared)
        }
        .onAppear { appeared = true }
        .alert(Copy.discardTitle, isPresented: $confirmingCancel) {
            Button(Copy.discardConfirm, role: .destructive) {
                state.cancel()
                onCancel()
            }
            Button(Copy.discardKeep, role: .cancel) {}
        } message: {
            Text(Copy.discardMessage)
        }
    }

    // MARK: - Parts

    @ViewBuilder private var status: some View {
        VStack(spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                // The recording dot. Pulses under motion, stays solid without it —
                // reduce-motion users get a filled dot rather than nothing, because
                // this is the indicator that the mic is live.
                Circle()
                    .fill(Palette.accent)
                    .frame(width: 10, height: 10)
                    .opacity(pulse ? 1 : 0.35)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1).repeatForever(autoreverses: true),
                               value: pulse)
                Text(isPaused ? Copy.paused : Copy.recording)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            Text(Copy.title)
                .font(Typo.title1)
                .foregroundStyle(Palette.inkPrimary)
                .multilineTextAlignment(.center)
            Text(Copy.subtitle)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isPaused ? Copy.paused : Copy.recording)
        .accessibilityAddTraits(.isHeader)
    }

    /// Live input levels.
    ///
    /// The only honest proof on screen that the microphone is working — a label
    /// reading "Recording" says the same thing whether or not any sound is arriving.
    /// Hidden from VoiceOver: the elapsed time below carries the same information in a
    /// form that can be spoken.
    @ViewBuilder private var waveform: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(Palette.primary.opacity(0.25 + level * 0.75))
                    .frame(width: 3, height: max(4, level * 56))
            }
        }
        .frame(height: 56)
        .animation(reduceMotion ? nil : .linear(duration: 0.05), value: state.recorder.levels.count)
        .accessibilityHidden(true)
    }

    /// Right-padded to a fixed count so the waveform grows from the right rather than
    /// stretching to fill, which would make quiet moments look like loud ones.
    private var bars: [Double] {
        let levels = state.recorder.levels
        let missing = ConsultationRecorder.levelWindow - levels.count
        return missing > 0 ? Array(repeating: 0, count: missing) + levels : levels
    }

    @ViewBuilder private var elapsed: some View {
        VStack(spacing: Space.s2) {
            Text(ConsultationTranscript.timecode(state.recorder.elapsed))
                .font(Typo.title2)
                .monospacedDigit()
                .foregroundStyle(Palette.inkPrimary)
                .contentTransition(.numericText())
            if state.recorder.elapsed > 900 {
                // Past fifteen minutes, transcription starts to take long enough that
                // a clinician should know before they stop rather than after.
                Text(Copy.longConsultation)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Copy.elapsedLabel(state.recorder.elapsed))
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: Space.s3) {
            PrimaryButton(Copy.finish) {
                PuffleyHaptic.commit.perform()
                state.finishRecording()
            }
            HStack(spacing: Space.s3) {
                SecondaryButton(isPaused ? Copy.resume : Copy.pause) {
                    PuffleyHaptic.selection.perform()
                    isPaused ? state.recorder.resume() : state.recorder.pause()
                }
                SecondaryButton(Copy.discard) {
                    PuffleyHaptic.selection.perform()
                    confirmingCancel = true
                }
            }
        }
    }

    private var isPaused: Bool { state.recorder.state == .paused }
    private var pulse: Bool { appeared && !isPaused }

    enum Copy {
        static let recording = "Recording"
        static let paused = "Paused"
        static let title = "Just talk as you normally would"
        static let subtitle = "Puffley is listening, not joining in. You'll review everything it heard."
        static let longConsultation = "This is a long one — transcribing may take a minute."
        static let finish = "Finish and review"
        static let pause = "Pause"
        static let resume = "Resume"
        static let discard = "Discard"

        static let discardTitle = "Discard this recording?"
        static let discardMessage = "The audio will be deleted and nothing will be drafted. This can't be undone."
        static let discardConfirm = "Discard"
        static let discardKeep = "Keep recording"

        static func elapsedLabel(_ seconds: TimeInterval) -> String {
            let total = Int(seconds)
            let minutes = total / 60
            let secs = total % 60
            if minutes == 0 { return "Recording, \(secs) seconds" }
            return "Recording, \(minutes) minute\(minutes == 1 ? "" : "s") \(secs) seconds"
        }
    }
}

#if DEBUG
#Preview("Recording") {
    RecordingView(state: ClinicSessionState())
}
#endif
