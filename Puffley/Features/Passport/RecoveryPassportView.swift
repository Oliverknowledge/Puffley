import SwiftUI

/// The Recovery Passport — the person's recovery identity as ONE object.
///
/// The single entry point for the feature: hand it a `PassportSnapshot` and it
/// renders. It holds no global state, reads no store, and computes no number; it
/// only lays out what `PassportBuilder` produced, so it is trivially wireable
/// anywhere.
///
/// **Wallet discipline.** One serif headline, at most three facts, one authority
/// line. Nothing else is on the primary face. Everything longer — the full hedged
/// sentences, the method, any Claude reading — lives behind
/// `PassportDetailSheet`.
///
/// **Visual language.** The card is the app's own `CardChrome` geometry (surface
/// fill, `Radius.card`, hairline, the v2 restrained shadow), with two departures
/// that make it read as a *pass* rather than a card: a `Sky.clear` gradient band
/// behind the headline (Puffley's weather identity, static — this object never
/// animates its sky), and a notched ticket divider between the band and the facts.
/// The divider is a solid hairline: dashes are reserved for `.claudeReading`
/// containers and must not be spent on decoration.
public struct RecoveryPassportView: View {
    private let snapshot: PassportSnapshot

    @State private var appeared = false

    public init(snapshot: PassportSnapshot) {
        self.snapshot = snapshot
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                RecoveryPassportCard(snapshot: snapshot)
                    .padding(.horizontal, Space.s5)
                    .padding(.top, Space.s6)
                    .padding(.bottom, Space.s8)
                    .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }

}

/// The pass itself, without screen chrome — no `ScrollView`, no canvas, no safe-area
/// claim. Split out of `RecoveryPassportView` so the Passport can sit inside a host
/// that already scrolls (the Learn tab) without nesting one scroll view in another.
///
/// It owns its own disclosure sheet, so embedding it requires no state from the host.
public struct RecoveryPassportCard: View {
    private let snapshot: PassportSnapshot

    @State private var showingDetail = false
    @State private var appeared = false
    /// Momentary confirmation on the copy button — a copy with no feedback reads as a
    /// dead control, and people tap it again.
    @State private var copied = false

    public init(snapshot: PassportSnapshot) {
        self.snapshot = snapshot
    }

    public var body: some View {
        VStack(spacing: Space.s5) {
            pass
            if !snapshot.isEmpty {
                disclosureButton
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showingDetail) {
            PassportDetailSheet(snapshot: snapshot)
        }
    }

    // MARK: The pass

    private var pass: some View {
        VStack(spacing: 0) {
            band
            TicketDivider()
            body(for: snapshot)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        // The v2 restrained shadow (ui-spec-v2 §4), matching every other card.
        .shadow(color: Color.black.opacity(0.04), radius: 12, x: 0, y: 4)
    }

    /// The headline band. `Sky.clear` is the calm default weather — the sky the
    /// craving pause clears *to* — so the pass always reads as settled, whatever the
    /// numbers say. Never punitive, never a status colour.
    private var band: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack(alignment: .center, spacing: Space.s2) {
                Text("Recovery passport")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                Spacer(minLength: Space.s3)
                PuffleyMascot(.settled, size: 36)
            }

            Text(snapshot.headline)
                .font(Typo.title1)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Sky.clear.gradient.linear)
    }

    @ViewBuilder
    private func body(for snapshot: PassportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            if let emptyBody = snapshot.emptyBody {
                Text(emptyBody)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                factGrid
                // The attribution attributes *facts*. The empty pass already makes the
                // same promise in its one sentence, and repeating it there would turn
                // the single dignified empty state into two lines saying one thing.
                attribution
                copyForClinician
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surface)
    }

    /// The facts as a two-column grid.
    ///
    /// **Why a grid and not the old single column.** A clinician reads this across a desk
    /// with a patient waiting, and a stack of five full-width rows pushes half of them off
    /// the fold — the number and the clinician's own target ended up furthest apart when
    /// they are the two most likely to be compared. Paired columns put the whole Passport
    /// in one glance.
    ///
    /// `clinicianPlan` is deliberately excluded from the pairing and spans the full width
    /// below: it is the one fact that carries a named human's authority, and putting it
    /// side by side with a self-reported count would flatten that difference.
    private var factGrid: some View {
        let spanning = snapshot.facts.filter { $0.kind == .clinicianPlan }
        let paired = snapshot.facts.filter { $0.kind != .clinicianPlan }

        // `Grid` rather than stacked `HStack`s: it gives every column one width and every
        // row one height, so cells whose text wraps to different lengths still line up.
        // Nested HStacks let each row size itself, which is what made the labels sit at
        // four different heights down the card.
        return VStack(alignment: .leading, spacing: Space.s4) {
            Grid(alignment: .topLeading,
                 horizontalSpacing: Space.s4,
                 verticalSpacing: Space.s4) {
                ForEach(Array(stride(from: 0, to: paired.count, by: 2)), id: \.self) { row in
                    GridRow {
                        factCell(paired[row])
                        if row + 1 < paired.count {
                            factCell(paired[row + 1])
                        } else {
                            // An odd final fact keeps its half width rather than
                            // stretching, so the column rhythm survives an odd count.
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
            .staggeredEntrance(appeared, index: 0)

            ForEach(Array(spanning.enumerated()), id: \.element.id) { index, fact in
                Divider().overlay(Palette.hairline)
                factRow(fact)
                    .staggeredEntrance(appeared, index: 1 + index)
            }
        }
    }

    /// A single cell in the grid: the same hierarchy as `factRow` without the leading
    /// glyph, which at half width costs more room than it earns.
    private func factCell(_ fact: PassportFact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(fact.label)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Text(fact.value)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)

            if let detail = fact.detail {
                Text(detail)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassportCopy.factAccessibilityLabel(fact))
    }

    /// Copy the whole Passport as text a clinician can paste into a note.
    ///
    /// Nobody scrolls a phone UI while a patient waits. The text carries exactly the facts
    /// above plus the attribution — see `PassportClinicianSummary` for why that last line
    /// is not optional.
    @ViewBuilder private var copyForClinician: some View {
        if let summary = PassportClinicianSummary.text(from: snapshot) {
            Button {
                UIPasteboard.general.string = summary
                PuffleyHaptic.commit.perform()
                withAnimation(.easeOut(duration: 0.2)) { copied = true }
                // Long enough to be read, short enough that the button is ready again
                // before anyone wants it.
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    withAnimation(.easeOut(duration: 0.2)) { copied = false }
                }
            } label: {
                HStack(spacing: Space.s2) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(Typo.footnote.weight(.semibold))
                    Text(copied ? Copy.copied : Copy.copy)
                        .font(Typo.footnote.weight(.semibold))
                }
                .foregroundStyle(Palette.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s3)
                .background(Palette.primaryTint,
                            in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Copy.copyAccessibility)
        }
    }

    enum Copy {
        static let copy = "Copy for my clinician"
        static let copied = "Copied"
        static let copyAccessibility =
            "Copy this summary as text, to share with a clinician"
    }

    /// Wallet's label/value pair: a quiet unit-bearing label, a large scannable
    /// value, and at most one short line of context.
    private func factRow(_ fact: PassportFact) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: fact.kind.glyph)
                .font(.system(size: IconSize.leadingSymbol, weight: .regular))
                .foregroundStyle(Palette.primary)
                .frame(width: IconSize.leadingSymbol)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.s1) {
                Text(fact.label)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)

                Text(fact.value)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = fact.detail {
                    Text(detail)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassportCopy.factAccessibilityLabel(fact))
    }

    /// The pass's authority line. Carries the `.appRecorded` glyph because that is
    /// literally its claim: everything above was recorded, not inferred. This is
    /// also what makes the pass complete with nobody else attached — it is signed by
    /// the person's own logs, not by an institution.
    private var attribution: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            // The shared provenance vocabulary (glyph, tint, weight) at footnote
            // scale — `ProvenanceGlyph` is fixed at the 20pt leading-symbol size,
            // which would tower over this line.
            Image(systemName: ProvenanceLevel.appRecorded.glyph)
                .font(Typo.footnote.weight(ProvenanceLevel.appRecorded.glyphWeight))
                .foregroundStyle(ProvenanceLevel.appRecorded.tint)
                .accessibilityHidden(true)
            Text(snapshot.attribution)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var disclosureButton: some View {
        SecondaryButton(PassportCopy.disclosureTitle) {
            PuffleyHaptic.selection.perform()
            showingDetail = true
        }
    }
}

// MARK: - Ticket divider

/// The one visual cue that says "pass, not card": a hairline rule with a notch bitten
/// out of each edge. The notches are canvas-coloured circles that sit half outside the
/// pass and are cut by the parent's `clipShape`, so they read as punched holes without
/// any masking maths.
private struct TicketDivider: View {
    private let notchDiameter: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(height: 1)
            .overlay(alignment: .leading) { notch.offset(x: -notchDiameter / 2) }
            .overlay(alignment: .trailing) { notch.offset(x: notchDiameter / 2) }
            .accessibilityHidden(true)
    }

    /// Canvas fill so the bite matches the page behind the pass, plus a hairline arc —
    /// without the stroke the notch is invisible, because canvas sits within a few
    /// percent of both the sky band above it and the surface below.
    private var notch: some View {
        Circle()
            .fill(Palette.canvas)
            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            .frame(width: notchDiameter, height: notchDiameter)
    }
}

// MARK: - Staggered entrance

private extension View {
    /// `pageEntrance` with the per-child delay `Motion.staggerStep` documents but does
    /// not itself provide. Same treatment (opacity 0→1, +12→0 offset), same curve,
    /// same Reduce Motion contract — the facts simply arrive one after another.
    func staggeredEntrance(_ isVisible: Bool, index: Int) -> some View {
        modifier(StaggeredEntranceModifier(isVisible: isVisible, index: index))
    }
}

private struct StaggeredEntranceModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isVisible: Bool
    let index: Int

    func body(content: Content) -> some View {
        // Motion caps the stagger index at 6 so a long list never crawls in.
        let delay = Double(min(index, 6)) * Motion.staggerStep
        return content
            .opacity(isVisible ? 1 : 0)
            .offset(y: (reduceMotion || isVisible) ? 0 : Motion.pageEntranceOffset)
            .animation(reduceMotion ? nil : Motion.pageEntrance.delay(delay), value: isVisible)
    }
}

#if DEBUG
#Preview("Passport — three facts") {
    RecoveryPassportView(snapshot: PassportPreview.full)
}

#Preview("Passport — two facts (early days)") {
    RecoveryPassportView(snapshot: PassportPreview.earlyDays)
}

#Preview("Passport — quit-by countdown") {
    RecoveryPassportView(snapshot: PassportPreview.quitByDate)
}

#Preview("Passport — staying off") {
    RecoveryPassportView(snapshot: PassportPreview.stayingOff)
}

#Preview("Passport — empty") {
    RecoveryPassportView(snapshot: PassportPreview.empty)
}

#Preview("Passport — 320pt") {
    RecoveryPassportView(snapshot: PassportPreview.full)
        .frame(width: 320)
}

#Preview("Passport — XXXL Dynamic Type") {
    RecoveryPassportView(snapshot: PassportPreview.full)
        .environment(\.dynamicTypeSize, .xxxLarge)
}

#Preview("Passport — accessibility3") {
    RecoveryPassportView(snapshot: PassportPreview.full)
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
