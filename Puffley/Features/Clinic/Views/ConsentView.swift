import SwiftUI

/// Consent, before the microphone exists.
///
/// **Nothing on this screen touches the mic.** The permission prompt fires on the tap,
/// with the reasons already read — an iOS dialog that appears before someone knows
/// why is one they decline, and a declined mic is a feature that never runs.
///
/// The four lines below are the honest, complete list of what happens to the
/// recording. The third one — that the audio is deleted once the words are out of it —
/// is the one that usually decides whether a patient says yes, so it is not buried.
struct ConsentView: View {
    @Bindable var state: ClinicSessionState
    var onCancel: () -> Void = {}

    @State private var appeared = false
    @FocusState private var focus: Field?

    private enum Field { case clinician, patient }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            // A plain `ScrollView`, not `FittingScrollView`: that renders its content
            // directly at non-accessibility sizes, which suits the short, centred
            // craving screens it was built for but collapses the leading `Spacer` on a
            // screen this long — putting the title under the status bar. This screen
            // has more content than a phone shows at any text size, so it always
            // scrolls.
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    promises
                    names
                    actions
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s7)
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.title)
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(Copy.subtitle)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var promises: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(Array(Copy.promises.enumerated()), id: \.offset) { index, promise in
                HStack(alignment: .top, spacing: Space.s3) {
                    Image(systemName: promise.symbol)
                        .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                        .foregroundStyle(Palette.primary)
                        .frame(width: IconSize.leadingSymbol)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(promise.title)
                            .font(Typo.bodyEmphasis)
                            .foregroundStyle(Palette.inkPrimary)
                        Text(promise.detail)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                // Staggered, capped — the cap keeps the last line from arriving late
                // enough to feel like a separate event.
                .pageEntrance(appeared)
                .animation(Motion.pageEntrance.delay(Double(min(index, 6)) * Motion.staggerStep), value: appeared)
            }
        }
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(Palette.hairline, lineWidth: 1))
    }

    @ViewBuilder private var names: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            field(Copy.clinicianLabel, Copy.clinicianPrompt, text: $state.clinicianName, field: .clinician)
            field(Copy.patientLabel, Copy.patientPrompt, text: $state.patientFirstName, field: .patient)
            Text(Copy.namesNote)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func field(_ label: String, _ prompt: String,
                                    text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(label)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            TextField(prompt, text: text)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(field == .clinician ? .next : .done)
                .focused($focus, equals: field)
                .onSubmit { focus = field == .clinician ? .patient : nil }
                .padding(Space.s4)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(focus == field ? Palette.primary : Palette.hairline, lineWidth: 1))
                .animation(Motion.control, value: focus)
                .accessibilityLabel(label)
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: Space.s3) {
            PrimaryButton(Copy.start, isEnabled: canStart) {
                PuffleyHaptic.commit.perform()
                focus = nil
                Task { await state.beginRecording() }
            }
            // Always available, never buried. A clinician who would rather not record
            // — or a patient who declines — must still be able to issue a plan, and
            // the review screen works perfectly well with nothing extracted into it.
            TertiaryButton(Copy.byHand) {
                PuffleyHaptic.selection.perform()
                focus = nil
                state.startBlankDraft()
            }
            TertiaryButton(Copy.cancel) {
                PuffleyHaptic.selection.perform()
                onCancel()
            }
        }
    }

    /// The clinician's name is required before recording, not after.
    ///
    /// It is the only field that makes clinician authorship *true* rather than
    /// implied, and asking for it here means it is never the thing standing between a
    /// finished consultation and a plan — with the patient sitting there waiting.
    private var canStart: Bool { !state.clinicianName.trimmed.isEmpty }

    enum Copy {
        static let title = "Record this consultation?"
        static let subtitle = "Puffley will listen, then draft a plan from what you both agree. You'll check every line before anything is issued."

        struct Promise { let symbol: String; let title: String; let detail: String }

        static let promises: [Promise] = [
            .init(symbol: "text.quote",
                  title: "Every line will quote what was said",
                  detail: "Nothing goes in the plan unless one of you said it. You'll see the words behind each item."),
            .init(symbol: "hand.raised",
                  title: "Puffley won't decide anything",
                  detail: "It reads and organises. You approve. Nothing reaches the patient's app until you do."),
            .init(symbol: "trash",
                  title: "The recording is deleted",
                  detail: "As soon as the words are transcribed, the audio is destroyed. Only the plan you approve leaves this room."),
            .init(symbol: "pills",
                  title: "Medication stays with you",
                  detail: "Puffley never advises on medicines between appointments, whatever the plan says."),
        ]

        static let clinicianLabel = "Your name"
        static let clinicianPrompt = "Dr A. Chen"
        static let patientLabel = "Patient's first name"
        static let patientPrompt = "Optional"
        static let namesNote = "Your name is shown to the patient as the author of the plan. Their first name is only used to address them in the app."

        static let start = "I have consent — start recording"
        static let byHand = "Write the plan by hand instead"
        static let cancel = "Not now"
    }
}


#if DEBUG
#Preview("Consent") {
    ConsentView(state: ClinicSessionState())
}
#endif
