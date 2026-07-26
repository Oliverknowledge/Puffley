import SwiftUI

/// The Recovery Passport's progressive disclosure — everything the 30-second face
/// deliberately left out.
///
/// One fact per section, each shown as the full hedged sentence rather than the
/// face's compressed line, then the method, then (only if there is one) Puffley's
/// reading. Order matters: **recorded facts first, a reading last and visibly
/// lighter**, so the person reads what happened before they read an interpretation
/// of it.
///
/// Mirrors `HowCalculatedSheet`'s chrome (NavigationStack over a canvas ScrollView
/// with a "Done" confirmation action) so every "what's behind this" surface in the
/// app feels like the same drawer.
struct PassportDetailSheet: View {
    let snapshot: PassportSnapshot

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    ForEach(snapshot.facts) { fact in
                        factSection(fact)
                    }

                    methodSection

                    if let reading = snapshot.reading {
                        readingSection(reading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s8)
            }
            .background(Palette.canvas)
            .navigationTitle(PassportCopy.disclosureTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.primary)
                }
            }
        }
    }

    /// A recorded fact: full-ink body at `.appRecorded` weight, no container. This is
    /// what happened.
    private func factSection(_ fact: PassportFact) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(fact.label)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkTertiary)
            Text(fact.expanded)
                .font(Typo.body)
                .foregroundStyle(ProvenanceLevel.appRecorded.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var methodSection: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("How these were counted")
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkTertiary)
            Text(snapshot.method)
                .font(Typo.callout)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Puffley's reading, at `.claudeReading` weight — muted ink inside the tentative
    /// dashed container. It can never be mistaken for one of the counted facts above,
    /// and its absence leaves no hole: the section simply isn't there.
    private func readingSection(_ reading: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                ProvenanceGlyph(.claudeReading)
                Text(PassportCopy.readingTitle)
                    .font(Typo.subhead)
                    .foregroundStyle(ProvenanceLevel.claudeReading.tagColor)
            }
            Text(reading)
                .font(Typo.body)
                .foregroundStyle(ProvenanceLevel.claudeReading.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .provenanceContainer(.claudeReading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Detail — three facts + reading") {
    PassportDetailSheet(snapshot: PassportPreview.full)
}

#Preview("Detail — no reading") {
    PassportDetailSheet(snapshot: PassportPreview.earlyDays)
}

#Preview("Detail — accessibility3") {
    PassportDetailSheet(snapshot: PassportPreview.full)
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
