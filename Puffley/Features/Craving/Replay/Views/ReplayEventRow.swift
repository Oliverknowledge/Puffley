import SwiftUI

/// One timeline event in Craving Replay (contract §8, P-R4). Provenance is the
/// safety-critical visual language here — a fact must NEVER read with the same
/// weight as a cautious reading:
///
/// - `.appRecorded`: plain, full-strength ink, solid connector — the engine's truth.
/// - `.userReported`: the person's own account — a quotation treatment, `inkSecondary`.
/// - `.claudeInterpretation`: visibly tentative — muted `inkTertiary`, a dashed card,
///   never boxed the same as a fact.
///
/// The fact/interpretation text is ONE combined VoiceOver element (provenance tag +
/// text, so the distinction survives without sight); the edit/remove affordance is a
/// separate, independently focusable control — never folded into that label.
struct ReplayEventRow: View {
    let event: CravingReplayEvent
    let isLast: Bool
    let canEdit: Bool
    let canRemove: Bool
    let onEdit: (String) -> Void
    let onRemove: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isEditing = false
    @State private var draftText = ""

    /// The exact combined VoiceOver label — provenance tag first, then the text, then
    /// (when known) the time. Kept in sync with `ReplayAccessibilityTests`.
    private var voiceOverLabel: String {
        var label = "\(ReplayCopy.provenanceTag(for: event.source)). \(event.text)"
        if let timestamp = event.timestamp {
            label += " \(timestamp.formatted(date: .omitted, time: .shortened))."
        }
        return label
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            connector

            content
                .accessibilityElement(children: .combine)
                .accessibilityLabel(voiceOverLabel)

            Spacer(minLength: 0)

            if !isEditing && (canEdit || canRemove) {
                menu
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The shared provenance level for this event's source (see `Provenance`). The
    /// row's glyph, text colour, quotation, and container all derive from it, so
    /// Replay stays in lockstep with Personal Patterns and the Claude plan.
    private var level: ProvenanceLevel {
        switch event.source {
        case .appRecorded:          return .appRecorded
        case .userReported:         return .userWords
        case .claudeInterpretation: return .claudeReading
        }
    }

    // MARK: Connector — a leading provenance glyph, with the timeline spine below

    private var connector: some View {
        VStack(spacing: Space.s1) {
            ProvenanceGlyph(level)
            if !isLast {
                connectorLine
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: IconSize.leadingSymbol)
        .padding(.top, Space.s1)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var connectorLine: some View {
        if event.source == .claudeInterpretation {
            Line().stroke(style: StrokeStyle(lineWidth: 2, dash: [3, 4])).fill(Palette.hairline)
        } else {
            Palette.hairline
        }
    }

    // MARK: Content (provenance-distinct, driven by the shared `Provenance` language)

    /// One content builder for all three sources. The visual weight — text colour,
    /// quotation, and the tentative dashed container — comes from `level`, so a
    /// Claude reading can never render as heavy as a recorded fact (the container is
    /// applied for `.claudeReading` only).
    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            tagRow
            editableText(color: level.textColor,
                         italic: level != .appRecorded,
                         quoted: level.isQuoted)
        }
        .padding(.vertical, Space.s1)
        .provenanceContainer(level)
    }

    private var tagRow: some View {
        HStack(spacing: Space.s2) {
            Text(ReplayCopy.provenanceTag(for: event.source))
                .font(Typo.caption)
                .foregroundStyle(level.tagColor)
            Spacer(minLength: 0)
            if let timestamp = event.timestamp {
                Text(timestamp.formatted(date: .omitted, time: .shortened))
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
    }

    @ViewBuilder
    private func editableText(color: Color, italic: Bool, quoted: Bool = false) -> some View {
        if isEditing {
            VStack(alignment: .leading, spacing: Space.s2) {
                TextField("", text: $draftText, axis: .vertical)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .textFieldStyle(.plain)
                HStack(spacing: Space.s3) {
                    TertiaryButton("Cancel") {
                        isEditing = false
                    }
                    TertiaryButton("Save") {
                        onEdit(draftText)
                        isEditing = false
                    }
                }
            }
        } else {
            Text(quoted ? "\u{201C}\(event.text)\u{201D}" : event.text)
                .font(Typo.body)
                .italic(italic)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Quiet edit/remove affordance (contract §8)

    private var menu: some View {
        Menu {
            if canEdit {
                Button {
                    draftText = event.text
                    isEditing = true
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
            }
            if canRemove {
                Button(role: .destructive) {
                    onRemove()
                } label: {
                    Label(event.source == .claudeInterpretation ? "This isn't right" : "Remove",
                          systemImage: event.source == .claudeInterpretation ? "xmark.circle" : "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Typo.body)
                .foregroundStyle(Palette.inkTertiary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More options")
    }
}

/// A single vertical line, used for the dashed interpretation connector (a `Rectangle`
/// cannot take a dashed `StrokeStyle`; a zero-height `Path` line can).
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

#if DEBUG
#Preview("Row — appRecorded") {
    ReplayEventRow(
        event: CravingReplayEvent(order: 0, source: .appRecorded, kind: .intervention,
                                   text: "You started a 5-minute pause.", timestamp: Date(),
                                   confidence: .high, supportingInputIDs: ["interventionUsed"]),
        isLast: false, canEdit: false, canRemove: false, onEdit: { _ in }, onRemove: {})
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("Row — userReported") {
    ReplayEventRow(
        event: CravingReplayEvent(order: 0, source: .userReported, kind: .context,
                                   text: "You said you'd just finished work.", confidence: .high,
                                   supportingInputIDs: ["userText"]),
        isLast: false, canEdit: true, canRemove: true, onEdit: { _ in }, onRemove: {})
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("Row — claudeInterpretation") {
    ReplayEventRow(
        event: CravingReplayEvent(order: 0, source: .claudeInterpretation, kind: .thought,
                                   text: "This may have been a negotiation thought.", confidence: .low,
                                   supportingInputIDs: ["userText"]),
        isLast: true, canEdit: false, canRemove: true, onEdit: { _ in }, onRemove: {})
    .padding(Space.s5)
    .background(Palette.canvas)
}
#endif
