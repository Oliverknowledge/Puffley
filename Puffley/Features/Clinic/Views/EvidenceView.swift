import SwiftUI

/// The evidence behind one extracted item.
///
/// This is the component the whole feature's credibility rests on, so it is built to
/// be *checked* rather than admired. It shows the exchange — what the patient said and
/// what the clinician answered — in the order it happened, with the cited words marked
/// inside the surrounding sentence rather than lifted out of it. A quote shown alone
/// can be a quote out of context; a quote shown inside the turn it came from cannot.
///
/// **Provenance is structural.** Quoted human speech renders at `.userWords`; nothing
/// here ever renders at `.appRecorded`, because an extraction is not a recorded fact.
/// The shared system in `Provenance.swift` decides the weights so this screen cannot
/// accidentally out-rank a fact elsewhere in the app.
struct EvidenceView: View {
    let citations: [EvidenceCitation]
    let transcript: ConsultationTranscript
    /// Shown when the clinician wrote the item themselves — there is no transcript
    /// evidence, and saying so plainly is the honest alternative to showing none.
    var isClinicianAuthored: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if isClinicianAuthored {
                authored
            } else if citations.isEmpty {
                noEvidence
            } else {
                ForEach(citations) { citation in
                    exchange(for: citation)
                }
            }
        }
    }

    // MARK: - The exchange

    /// One citation, shown inside the turns around it.
    @ViewBuilder private func exchange(for citation: EvidenceCitation) -> some View {
        let context = transcript.context(around: citation.turnID)
        VStack(alignment: .leading, spacing: Space.s2) {
            if context.isEmpty {
                // The turn is gone — only reachable if a draft outlived its
                // transcript. The quote is still shown, without a claim about where
                // in the recording it sits.
                quoteOnly(citation)
            } else {
                ForEach(context) { turn in
                    turnRow(turn, highlighting: turn.id == citation.turnID ? citation.quote : nil)
                }
            }
        }
        .padding(Space.s4)
        .background(Palette.surfaceSunken.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    @ViewBuilder private func turnRow(_ turn: ConsultationTranscript.Turn, highlighting quote: String?) -> some View {
        let isCited = quote != nil
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                if isCited { ProvenanceGlyph(.userWords) }
                Text("\(turn.speaker.label) · \(turn.timecode)")
                    .font(Typo.caption)
                    .foregroundStyle(isCited ? Palette.inkSecondary : Palette.inkTertiary)
            }
            Text(marked(turn.text, quote: quote))
                .font(Typo.footnote)
                // The cited turn is full-strength; its neighbours are context and
                // recede, so the eye lands on the quote without the surrounding words
                // being hidden.
                .foregroundStyle(isCited ? Palette.inkPrimary : Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isCited
                            ? "Cited. \(turn.speaker.label), at \(spoken(turn.timecode)). \(turn.text)"
                            : "\(turn.speaker.label), at \(spoken(turn.timecode)). \(turn.text)")
    }

    /// The turn's text with the cited words in medium weight.
    ///
    /// Matching is done on the normalised form — the same one the grounding check
    /// uses — because the quote and the transcript can differ in punctuation and
    /// still be the same words. When the span cannot be located the whole turn is
    /// returned unmarked: showing it plainly is right, and highlighting the wrong span
    /// would be worse than highlighting none.
    private func marked(_ text: String, quote: String?) -> AttributedString {
        var attributed = AttributedString(text)
        guard let quote, let range = Self.range(of: quote, in: text, attributed: attributed) else {
            return attributed
        }
        attributed[range].font = Typo.footnote.weight(.semibold)
        attributed[range].foregroundColor = Palette.inkPrimary
        return attributed
    }

    /// Locate the quote inside the turn, tolerating punctuation and case differences.
    ///
    /// Walks word by word rather than doing a plain `range(of:)`, because the two
    /// strings routinely differ in exactly the ways `range(of:)` cannot bridge — a
    /// comma the model dropped, a capital it normalised.
    static func range(of quote: String, in text: String,
                      attributed: AttributedString) -> Range<AttributedString.Index>? {
        let needle = ConsultationTranscript.normalised(quote)
        guard !needle.isEmpty else { return nil }

        // Index every word's span in the original string, then match on the
        // normalised sequence of words.
        var spans: [(word: String, range: Range<String.Index>)] = []
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard let start = text[cursor...].firstIndex(where: { $0.isLetter || $0.isNumber }) else { break }
            var end = start
            while end < text.endIndex, text[end].isLetter || text[end].isNumber || text[end] == "'" || text[end] == "\u{2019}" {
                end = text.index(after: end)
            }
            spans.append((ConsultationTranscript.normalised(String(text[start..<end])), start..<end))
            cursor = end
        }

        let words = needle.split(separator: " ").map(String.init)
        guard !words.isEmpty, spans.count >= words.count else { return nil }

        for start in 0...(spans.count - words.count) {
            let window = spans[start..<(start + words.count)]
            guard zip(window, words).allSatisfy({ $0.word == $1 }) else { continue }
            guard let lower = AttributedString.Index(window.first!.range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(window.last!.range.upperBound, within: attributed) else { return nil }
            return lower..<upper
        }
        return nil
    }

    // MARK: - The other two cases

    @ViewBuilder private func quoteOnly(_ citation: EvidenceCitation) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                ProvenanceGlyph(.userWords)
                Text(citation.attribution)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            Text("“\(citation.quote)”")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var authored: some View {
        Text(Copy.clinicianAuthored)
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s4)
            .background(Palette.surfaceSunken.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    @ViewBuilder private var noEvidence: some View {
        Text(Copy.noEvidence)
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `04:18` read aloud as "4 minutes 18 seconds". VoiceOver says "zero four colon
    /// one eight" otherwise, which is not a time.
    private func spoken(_ timecode: String) -> String {
        let parts = timecode.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return timecode }
        return "\(parts[0]) minutes \(parts[1]) seconds"
    }

    enum Copy {
        static let clinicianAuthored = "You added this during the review, so there's nothing from the recording behind it."
        static let noEvidence = "Nothing from the recording is attached to this."
    }
}

#if DEBUG
#Preview("Evidence") {
    ScrollView {
        EvidenceView(citations: [ClinicPreviewFixture.citation],
                     transcript: ClinicPreviewFixture.transcript)
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}
#endif
