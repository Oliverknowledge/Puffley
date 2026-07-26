import SwiftUI

/// One line of the draft plan: what it says, where it came from, and how to change it.
///
/// **A document, not a form field.** At rest this is a sentence with a quiet
/// attribution underneath — the kind of thing you read. Tapping it opens editing in
/// place; tapping the attribution reveals the exchange it came from. Neither is a
/// modal, because a modal per item would turn reviewing eight items into eight
/// context switches.
///
/// **Provenance is not decoration here.** An item the clinician wrote and an item the
/// AI read must never look alike, so the authorship badge is derived from the model
/// (`ConsultationDraft.Authorship`) rather than set by the caller, and it changes the
/// moment an edit does.
struct DraftItemRow: View {
    @Binding var item: ConsultationDraft.DraftItem
    let transcript: ConsultationTranscript
    /// Shown above the text — "Goal", "Trigger". The document's own structure.
    var label: String?
    /// Extra controls for the kinds of item that have them (an intervention's
    /// modality, an escalation's action).
    var accessory: AnyView?
    var characterLimit: Int = 90

    @State private var isEditing = false
    @State private var showingEvidence = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if let label {
                Text(label.uppercased())
                    .font(Typo.caption)
                    .tracking(0.6)
                    .foregroundStyle(Palette.inkTertiary)
            }

            if isEditing { editor } else { display }

            if let accessory, !item.isRemoved { accessory }

            footer

            if showingEvidence && !item.isRemoved {
                EvidenceView(citations: item.evidence,
                             transcript: transcript,
                             isClinicianAuthored: item.isClinicianAuthored)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(item.isRemoved ? Palette.hairline : borderColour, lineWidth: 1)
        )
        // A removed item stays legible rather than vanishing: "the AI proposed this
        // and I declined it" is information the clinician may want back.
        .opacity(item.isRemoved ? 0.55 : 1)
        .animation(Motion.control, value: item.isRemoved)
        .animation(Motion.control, value: isEditing)
        .animation(Motion.control, value: showingEvidence)
    }

    // MARK: - Text

    @ViewBuilder private var display: some View {
        Button {
            guard !item.isRemoved else { return }
            PuffleyHaptic.selection.perform()
            isEditing = true
            focused = true
        } label: {
            HStack(alignment: .top, spacing: Space.s3) {
                Text(item.text.isEmpty ? Copy.empty : item.text)
                    .font(Typo.title2)
                    .foregroundStyle(item.text.isEmpty ? Palette.inkTertiary : Palette.inkPrimary)
                    .strikethrough(item.isRemoved, color: Palette.inkTertiary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !item.isRemoved {
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.inkTertiary)
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(item.isRemoved)
        .accessibilityLabel(item.text.isEmpty ? Copy.empty : item.text)
        .accessibilityHint(item.isRemoved ? "" : Copy.editHint)
    }

    @ViewBuilder private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            TextField(Copy.empty, text: $item.text, axis: .vertical)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { isEditing = false }
                .padding(Space.s3)
                .background(Palette.surfaceSunken,
                            in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))

            HStack {
                // The schema's limit, enforced while typing rather than by truncating
                // later. A clinician must never discover their wording was cut by
                // reading it on the patient's phone.
                Text(Copy.remaining(characterLimit - item.text.count))
                    .font(Typo.caption)
                    .foregroundStyle(item.text.count > characterLimit ? Palette.destructive : Palette.inkTertiary)
                Spacer()
                if item.isEdited {
                    Button(Copy.revert) {
                        PuffleyHaptic.selection.perform()
                        item.text = item.extractedText
                    }
                    .font(Typo.caption)
                    .foregroundStyle(Palette.primary)
                }
                Button(Copy.done) {
                    PuffleyHaptic.selection.perform()
                    isEditing = false
                    focused = false
                }
                .font(Typo.caption.weight(.semibold))
                .foregroundStyle(Palette.primary)
            }
        }
    }

    // MARK: - Attribution

    /// The line under the text: who this came from, and the way in to the proof.
    @ViewBuilder private var footer: some View {
        HStack(spacing: Space.s3) {
            Button {
                PuffleyHaptic.selection.perform()
                showingEvidence.toggle()
            } label: {
                HStack(spacing: Space.s2) {
                    ProvenanceGlyph(provenance)
                    Text(attribution)
                        .font(Typo.caption)
                        .foregroundStyle(provenance.tagColor)
                        .lineLimit(1)
                    if !item.isClinicianAuthored && !item.evidence.isEmpty {
                        Image(systemName: showingEvidence ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(item.isRemoved)
            .accessibilityLabel(attribution)
            .accessibilityHint(item.evidence.isEmpty ? "" : Copy.evidenceHint)

            Spacer()

            Button(item.isRemoved ? Copy.restore : Copy.remove) {
                PuffleyHaptic.selection.perform()
                item.isRemoved.toggle()
                if item.isRemoved { isEditing = false; showingEvidence = false }
            }
            .font(Typo.caption)
            .foregroundStyle(item.isRemoved ? Palette.primary : Palette.inkTertiary)
        }
    }

    /// Which provenance level this item renders at.
    ///
    /// A clinician's own words are `.userWords` — a human said them. An extracted item
    /// is `.claudeReading`, and stays there even when its evidence is solid, because
    /// what the AI produced is a *reading of* what was said, not the saying of it.
    /// Nothing on this screen is ever `.appRecorded`.
    private var provenance: ProvenanceLevel {
        switch item.authorship {
        case .clinicianAuthored: return .userWords
        case .clinicianEdited:   return .userWords
        case .extracted:         return .claudeReading
        }
    }

    private var attribution: String {
        switch item.authorship {
        case .clinicianAuthored:
            return Copy.youAdded
        case .clinicianEdited:
            return Copy.youEdited
        case .extracted:
            guard let first = item.evidence.first else { return Copy.noSource }
            return item.evidence.count > 1
                ? Copy.fromBoth(first.attribution, count: item.evidence.count)
                : first.attribution
        }
    }

    private var borderColour: Color {
        item.isEdited || item.isClinicianAuthored ? Palette.primary.opacity(0.35) : Palette.hairline
    }

    enum Copy {
        static let empty = "Nothing yet — tap to write it"
        static let editHint = "Double tap to edit"
        static let evidenceHint = "Double tap to see what was said"
        static let remove = "Remove"
        static let restore = "Put back"
        static let revert = "Undo my edit"
        static let done = "Done"
        static let youAdded = "You added this"
        static let youEdited = "You edited this"
        static let noSource = "No source"

        static func remaining(_ n: Int) -> String {
            n < 0 ? "\(-n) too many" : "\(n) left"
        }

        static func fromBoth(_ first: String, count: Int) -> String {
            "\(first) + \(count - 1) more"
        }
    }
}

#if DEBUG
#Preview("Draft item") {
    @Previewable @State var item = ClinicPreviewFixture.draft().goal
    return ScrollView {
        DraftItemRow(item: $item, transcript: ClinicPreviewFixture.transcript, label: "Goal")
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}
#endif
