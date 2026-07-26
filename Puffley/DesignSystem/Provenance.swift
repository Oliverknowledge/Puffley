import SwiftUI

/// The shared **AI-provenance visual language** (atmospheric-redesign contract §5).
///
/// One place that answers "where did this sentence come from, and how sure are
/// we?" so the answer looks identical everywhere it is asked — Craving Replay,
/// Personal Patterns ("observation, not proof"), and the Claude plan ("why this
/// was suggested"). This treatment used to live, hand-tuned, inside
/// `ReplayEventRow`; extracting it keeps the three surfaces from drifting apart.
///
/// Three levels, deliberately unequal in visual weight:
///
/// - `.appRecorded` — the engine's own truth. A **solid, full-ink** glyph, primary
///   text, no container. This is fact.
/// - `.userWords` — the person's own account. A **quoted, secondary** treatment.
/// - `.claudeReading` — a cautious reading of their words. **Muted, tentative, a
///   dashed container** — visibly lighter than a fact.
///
/// **Safety invariant (absolute):** a Claude reading must NEVER render with the
/// same visual weight as a recorded fact. That is enforced structurally here — the
/// tint, the text colour, the glyph weight, and the container treatment all differ,
/// and `.claudeReading` is the only level that carries the tentative container.
/// This is presentation-only: no chat bubbles, no logo-as-decoration, no numbers,
/// no intelligence claims. It maps a source to how it should *look*, nothing more.
public enum ProvenanceLevel {
    /// The engine recorded this — an intervention, an outcome, a known-time context.
    case appRecorded
    /// Something the person explicitly said.
    case userWords
    /// A cautious reading of the person's words. Never a fact.
    case claudeReading

    /// The leading SF Symbol for this level. A filled mark for fact, a quotation
    /// mark for the person's words, and Puffley's own cloud for its (tentative)
    /// reading — the cloud reads as "Puffley thinks", not as an intelligence badge.
    public var glyph: String {
        switch self {
        case .appRecorded:   return "checkmark.circle.fill"
        case .userWords:     return "quote.opening"
        case .claudeReading: return "cloud"
        }
    }

    /// The glyph tint. Full-strength primary for fact, stepping down to a muted
    /// tertiary ink for a reading — so the eye ranks them without reading a word.
    public var tint: Color {
        switch self {
        case .appRecorded:   return Palette.primary
        case .userWords:     return Palette.inkSecondary
        case .claudeReading: return Palette.inkTertiary
        }
    }

    /// The body-text colour for content at this level — fact is full ink, a reading
    /// is the lightest ink Puffley uses for content.
    public var textColor: Color {
        switch self {
        case .appRecorded:   return Palette.inkPrimary
        case .userWords:     return Palette.inkSecondary
        case .claudeReading: return Palette.inkTertiary
        }
    }

    /// The provenance tag's own colour (the small "where from" label). Fact and the
    /// person's words share a secondary label; a reading's label stays tertiary.
    public var tagColor: Color {
        switch self {
        case .appRecorded, .userWords: return Palette.inkSecondary
        case .claudeReading:           return Palette.inkTertiary
        }
    }

    /// Glyph weight. A fact's mark is heavier than a reading's — one more axis on
    /// which a reading can never match a fact.
    public var glyphWeight: Font.Weight {
        switch self {
        case .appRecorded:   return .semibold
        case .userWords:     return .regular
        case .claudeReading: return .regular
        }
    }

    /// The person's words get a quotation treatment (italic, curly quotes).
    public var isQuoted: Bool { self == .userWords }

    /// ONLY a Claude reading carries the tentative, dashed, sunken container. This is
    /// the strongest single signal that keeps a reading from ever boxing like a fact.
    public var usesTentativeContainer: Bool { self == .claudeReading }
}

/// The small leading provenance glyph, sized to the design system's leading-symbol
/// role so it lines up with the other leading marks across the app.
public struct ProvenanceGlyph: View {
    private let level: ProvenanceLevel

    public init(_ level: ProvenanceLevel) { self.level = level }

    public var body: some View {
        Image(systemName: level.glyph)
            .font(.system(size: IconSize.leadingSymbol, weight: level.glyphWeight))
            .foregroundStyle(level.tint)
            .accessibilityHidden(true)
    }
}

public extension View {
    /// Wraps content in the level's container treatment. Only `.claudeReading`
    /// applies a container (muted sunken fill + dashed hairline); every other level
    /// is returned unchanged, so a fact is never boxed like a reading.
    @ViewBuilder
    func provenanceContainer(_ level: ProvenanceLevel) -> some View {
        if level.usesTentativeContainer {
            self
                .padding(Space.s3)
                .background(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .fill(Palette.surfaceSunken.opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Palette.hairline)
                )
        } else {
            self
        }
    }
}

#if DEBUG
#Preview("Provenance levels") {
    VStack(alignment: .leading, spacing: Space.s5) {
        ForEach([ProvenanceLevel.appRecorded, .userWords, .claudeReading], id: \.glyph) { level in
            HStack(alignment: .top, spacing: Space.s3) {
                ProvenanceGlyph(level)
                Text("Sample content at this provenance level.")
                    .font(Typo.body)
                    .italic(level.isQuoted)
                    .foregroundStyle(level.textColor)
                    .provenanceContainer(level)
            }
        }
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
#endif
