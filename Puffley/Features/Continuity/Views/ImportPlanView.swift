import SwiftUI
import UIKit

/// Receiving a clinician's Continuity Plan.
///
/// **Two ways in, one door.** The camera scanner and the paste field both produce a
/// string and hand it to `ContinuityPlanImporter`; neither has any validation of its
/// own. The paste path is the one that must be flawless — it is the only one that
/// works on a simulator, and it is also the fallback when a camera is refused, a
/// screen is too glary to read, or the code arrives by email.
///
/// **Nothing is fetched.** The plan is inside the code. There is no account to make,
/// no link to follow, and nothing about the patient leaves the device to get it.
struct ImportPlanView: View {
    var store: ContinuityPlanStore = DefaultContinuityPlanStore.shared
    var onDone: () -> Void = {}

    @State private var code = ""
    @State private var imported: ContinuityPlan?
    @State private var failure: ContinuityPlanError?
    @State private var showingScanner = false
    @State private var appeared = false
    /// True only between a successful import and the next thing the person does, so
    /// the confirmation is a moment rather than a permanent badge.
    @State private var justImported = false
    /// The entry field is hidden once a plan is in place — replacing one is a
    /// deliberate act, not the default thing to do on this screen.
    @State private var showingEntry = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollViewReader { scroller in
                FittingScrollView {
                    VStack(alignment: .leading, spacing: Space.s6) {
                        Spacer(minLength: Space.s7)
                        intro

                        if let plan = activePlan {
                            if justImported { confirmation(plan) }
                            ContinuityPlanSummaryView(plan: plan)
                            TertiaryButton("Remove this plan") {
                                PuffleyHaptic.selection.perform()
                                try? store.removePlan()
                                imported = nil
                                justImported = false
                                showingEntry = false
                                failure = nil
                            }
                        }

                        if showingEntry || activePlan == nil {
                            entry
                        } else {
                            TertiaryButton("Replace this plan") {
                                PuffleyHaptic.selection.perform()
                                showingEntry = true
                            }
                        }
                        if let failure { self.failureBlock(failure) }

                        Spacer(minLength: Space.s4)
                        TertiaryButton("Done") {
                            PuffleyHaptic.selection.perform()
                            onDone()
                        }
                        .padding(.bottom, Space.s6)
                    }
                    .padding(.horizontal, Space.s5)
                    .pageEntrance(appeared)
                }
                .onChange(of: justImported) { _, imported in
                    // A successful import has to be visible without anyone scrolling
                    // — including to a camera pointed at the phone.
                    guard imported else { return }
                    withAnimation { scroller.scrollTo(Anchor.confirmation, anchor: .top) }
                }
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showingScanner) {
            PlanQRScannerView { scanned in
                showingScanner = false
                code = scanned
                submit()
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Parts

    @ViewBuilder private var intro: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.title)
                .font(Typo.title1)
                .foregroundStyle(Palette.inkPrimary)
            Text(Copy.intro)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Shown once, immediately after an import lands. It states what changed in one
    /// line — the plan below it is the detail, this is the confirmation.
    @ViewBuilder private func confirmation(_ plan: ContinuityPlan) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: IconSize.leadingSymbol, weight: .semibold))
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            Text(Copy.imported(clinician: ContinuityAuthority.clinicianName(plan: plan) ?? "your clinician"))
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .id(Anchor.confirmation)
        .accessibilityAddTraits(.isHeader)
    }

    private enum Anchor: Hashable { case confirmation }

    @ViewBuilder private var entry: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.pasteLabel)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)

            // A vertical `TextField` rather than a `TextEditor`: it carries a prompt,
            // so the box shows what a plan code actually looks like instead of being
            // an empty rectangle, and it grows only as far as `lineLimit` allows.
            TextField(Copy.pastePrompt, text: $code, axis: .vertical)
                .lineLimit(3...5)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkPrimary)
                .padding(Space.s4)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(Copy.pasteLabel)

            PrimaryButton("Import plan", isEnabled: !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                PuffleyHaptic.selection.perform()
                submit()
            }

            // One tap from a code sitting on the clipboard — the likeliest way it
            // arrives when it did not come off a screen in the room.
            TertiaryButton("Paste from clipboard") {
                PuffleyHaptic.selection.perform()
                code = UIPasteboard.general.string ?? code
            }

            if PlanQRScannerView.isAvailable {
                SecondaryButton("Scan the code instead") {
                    PuffleyHaptic.selection.perform()
                    showingScanner = true
                }
            } else {
                Text(Copy.noCamera)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            #if DEBUG
            // Demo affordance: fills the field with a real, valid code so the paste
            // path can be shown end to end with no clinician tool present.
            TertiaryButton("Use the sample code") { code = ContinuityPlanFixture.code() }
            #endif
        }
    }

    /// The refusal, in two registers: what the person needs to do, then the precise
    /// cause for the clinician standing next to them. A plan that failed closed is
    /// only useful if someone can find out why.
    @ViewBuilder private func failureBlock(_ error: ContinuityPlanError) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(error.patientMessage)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(error.diagnostic)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Import

    private var activePlan: ContinuityPlan? { imported ?? (try? store.currentPlan()) }

    private func submit() {
        switch ContinuityPlanImporter(store: store)(code: code) {
        case .success(let plan):
            imported = plan
            failure = nil
            code = ""
            showingEntry = false
            justImported = true
            PuffleyHaptic.commit.perform()
        case .failure(let error):
            // Nothing is stored and nothing already stored is disturbed: an import
            // either replaces the plan wholesale or changes nothing at all. The code
            // is deliberately left in the field so a half-copied paste can be fixed
            // rather than retyped.
            failure = error
            justImported = false
        }
    }

    enum Copy {
        static let title = "Add your clinician's plan"
        static let intro = "If your clinician has given you a Puffley code, scan it or paste it here. The plan travels inside the code itself — nothing is downloaded, and nothing about you is sent anywhere."
        static let pasteLabel = "Paste the code"
        static let pastePrompt = "puffley://plan?v=1&d=…"
        static let noCamera = "No camera on this device — paste the code above instead."

        /// Says what changed, in the present tense, in one line.
        static func imported(clinician: String) -> String {
            "Plan imported. Puffley is working to \(clinician)'s plan from here."
        }
    }
}

#if DEBUG
#Preview("Import plan — empty") {
    ImportPlanView(store: InMemoryContinuityPlanStore())
}

#Preview("Import plan — already imported") {
    ImportPlanView(store: InMemoryContinuityPlanStore(try! ContinuityPlanDecoder.decode(ContinuityPlanFixture.json())))
}
#endif
