import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// The approved plan, now in force.
///
/// **The consultation runs on the patient's own phone**, so approval activates the
/// plan here rather than producing something for this phone to scan from its own
/// screen. That is what the screen leads with: the plan is already working.
///
/// **The QR is kept, and demoted.** It remains the right answer when the clinician
/// recorded on *their* device and the patient's is a different phone — and the code
/// contains the whole plan, so nothing is fetched when it is scanned: no server to be
/// down, no link that outlives the appointment, nothing about the patient leaving the
/// room. That property belongs to `ContinuityPlanCode`; this screen is the other half
/// of a transport the app already implements, which is why the receiving side needed no
/// change to accept plans from here.
struct PlanHandoffView: View {
    let plan: ContinuityPlan
    let code: String
    /// Whether the plan was actually written to this device's store. False only when
    /// this screen is shown outside the live flow (previews, `-clinicStage handoff`),
    /// where claiming the plan is active would be a lie about persistence.
    var activatedOnThisDevice = false
    var onDone: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var revealed = false
    @State private var copied = false
    @State private var showingCode = false
    @State private var showingProof = false
    /// Whether the "different phone" section is open. Collapsed by default: on the
    /// common path the plan is already where it needs to be.
    @State private var showingQR = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            // Always scrolls: a full-size QR plus instructions and three controls is
            // taller than a phone at any text size. (`FittingScrollView` renders
            // directly below accessibility sizes, which would clip the last control.)
            ScrollView {
                VStack(spacing: Space.s6) {
                    header
                    if activatedOnThisDevice {
                        activeConfirmation
                        actions
                        otherPhoneSection
                    } else {
                        qr
                        instructions
                        actions
                    }
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s7)
                .pageEntrance(appeared)
            }
        }
        .onAppear {
            appeared = true
            // A beat before the code appears, so the approval reads as having
            // completed rather than the screen having merely changed.
            withAnimation(reduceMotion ? nil : Motion.pageEntrance.delay(0.15)) { revealed = true }
            #if DEBUG
            // `-clinicStage proof` opens straight onto the proof sheet, so the demo's
            // closing beat is one launch rather than a launch and a scroll.
            if ProcessInfo.processInfo.arguments.contains("-clinicStage"),
               ProcessInfo.processInfo.arguments.contains("proof") {
                showingProof = true
            }
            #endif
        }
        .sheet(isPresented: $showingCode) { codeSheet }
        .sheet(isPresented: $showingProof) {
            ContinuityProofView(plan: plan) { showingProof = false }
        }
    }

    @ViewBuilder private var header: some View {
        VStack(spacing: Space.s3) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            Text(activatedOnThisDevice ? Copy.titleActive : Copy.title)
                .font(Typo.title1)
                .foregroundStyle(Palette.inkPrimary)
                .multilineTextAlignment(.center)
            Text(activatedOnThisDevice
                 ? Copy.subtitleActive(patient: plan.patientFirstName.trimmed)
                 : Copy.subtitle(patient: plan.patientFirstName.trimmed))
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// What actually changed, stated as a fact about this phone. The plan is in the
    /// store by the time this renders, so the sentence is a report, not a promise.
    @ViewBuilder private var activeConfirmation: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ForEach(Copy.activePoints(clinician: plan.clinician.displayName.trimmed), id: \.self) { point in
                HStack(alignment: .top, spacing: Space.s3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Typo.footnote.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                        .accessibilityHidden(true)
                    Text(point)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .opacity(revealed || reduceMotion ? 1 : 0)
    }

    /// The QR, kept for the case it is actually for: the clinician recorded on their
    /// own phone and the patient's is a different device. Behind a disclosure because
    /// on the common path it answers a question nobody asked.
    @ViewBuilder private var otherPhoneSection: some View {
        VStack(spacing: Space.s4) {
            Divider().overlay(Palette.hairline)
            DisclosureGroup(isExpanded: $showingQR) {
                VStack(spacing: Space.s5) {
                    qr
                    instructions
                    SecondaryButton(copied ? Copy.copied : Copy.copy) {
                        PuffleyHaptic.selection.perform()
                        UIPasteboard.general.string = code
                        withAnimation(Motion.control) { copied = true }
                    }
                }
                .padding(.top, Space.s4)
            } label: {
                Text(Copy.otherPhone)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.primary)
            }
            .tint(Palette.primary)
        }
    }

    @ViewBuilder private var qr: some View {
        Group {
            if let image = QRCode.image(for: code) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    // A square, sized to the width it is given. A real plan is ~2 KB,
                    // which is a dense code — `maxWidth` alone let it settle at its
                    // intrinsic size, which was far too small for a phone camera to
                    // resolve the modules.
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(Space.s5)
                    // White regardless of anything else on screen: a QR code needs
                    // its quiet zone and its contrast, and Palette.surface is white.
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1))
            } else {
                // Generation cannot realistically fail at this size, but a screen that
                // renders nothing would leave the plan stranded — so the copyable code
                // is offered instead of an empty rectangle.
                unavailable
            }
        }
        .scaleEffect(revealed || reduceMotion ? 1 : 0.94)
        .opacity(revealed || reduceMotion ? 1 : 0)
        .accessibilityLabel(Copy.qrLabel)
    }

    @ViewBuilder private var unavailable: some View {
        VStack(spacing: Space.s3) {
            Image(systemName: "qrcode")
                .font(.system(size: 44))
                .foregroundStyle(Palette.inkTertiary)
            Text(Copy.qrUnavailable)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Space.s6)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    @ViewBuilder private var instructions: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ForEach(Array(Copy.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: Space.s3) {
                    Text("\(index + 1)")
                        .font(Typo.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkOnColor)
                        .frame(width: 20, height: 20)
                        .background(Palette.primary, in: Circle())
                        .accessibilityHidden(true)
                    Text(step)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: Space.s3) {
            PrimaryButton(Copy.done) {
                PuffleyHaptic.commit.perform()
                onDone()
            }
            // On the same-device path these live inside the "different phone" section,
            // where they are the alternative transport rather than a second CTA under
            // a plan that is already in force.
            if !activatedOnThisDevice {
                // The fallback that matters: a glary screen, a cracked camera, or a
                // patient who would rather have it by email. The code is the plan
                // either way, so neither route is second-class.
                SecondaryButton(copied ? Copy.copied : Copy.copy) {
                    PuffleyHaptic.selection.perform()
                    UIPasteboard.general.string = code
                    withAnimation(Motion.control) { copied = true }
                }
            }
            // The proof that this was worth doing. Offered rather than forced: a
            // clinician who has issued twenty plans does not need convincing, and the
            // patient is still sitting there.
            TertiaryButton(Copy.showProof) {
                PuffleyHaptic.selection.perform()
                showingProof = true
            }
            if !activatedOnThisDevice {
                TertiaryButton(Copy.showCode) {
                    PuffleyHaptic.selection.perform()
                    showingCode = true
                }
            }
        }
    }

    @ViewBuilder private var codeSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(Copy.codeIntro)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(code)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Palette.inkPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.s4)
                        .background(Palette.surfaceSunken,
                                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
                .padding(Space.s5)
            }
            .background(Palette.canvas)
            .navigationTitle(Copy.codeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Copy.codeDone) { showingCode = false }
                }
            }
        }
    }

    enum Copy {
        static let title = "The plan is ready"
        /// The same-device path. Present tense and past the point of instruction: the
        /// plan is not "ready to be transferred", it is working.
        static let titleActive = "The plan is active"

        static func subtitleActive(patient: String) -> String {
            patient.isEmpty
                ? "It's on this phone now. Puffley is working inside it from here."
                : "It's on \(patient)'s phone now. Puffley is working inside it from here."
        }

        /// What the plan actually changes, in three checkable facts. Named the
        /// clinician where there is one, because "your clinician asked" is the whole
        /// point of the boundary and an unnamed one is weaker.
        static func activePoints(clinician: String) -> [String] {
            let who = clinician.isEmpty ? "your clinician" : clinician
            return [
                "Puffley will offer what \(who) agreed to, and nothing else.",
                "Medication questions still come back to \(who) — Puffley saves them for your next appointment.",
                "You can read the whole plan any time in Settings.",
            ]
        }

        static let otherPhone = "Putting this on a different phone?"
        static let done = "Done"
        static let copy = "Copy the code"
        static let copied = "Copied"
        static let showCode = "Show the code as text"
        static let showProof = "See what this changes for them"
        static let qrLabel = "A QR code containing the approved plan."
        static let qrUnavailable = "The code couldn't be drawn. Copy it as text instead — it works exactly the same."

        static let codeTitle = "Plan code"
        static let codeDone = "Done"
        static let codeIntro = "This is the whole plan, encoded. Paste it into Puffley on the patient's phone — nothing is downloaded, and it works with no signal."

        static func subtitle(patient: String) -> String {
            patient.isEmpty
                ? "Scan this in Puffley to put it on the patient's phone."
                : "\(patient) can scan this in Puffley to put the plan on their phone."
        }

        static let steps = [
            "Open Puffley on the patient's phone.",
            "Go to Settings, then \u{201C}Add your clinician's plan\u{201D}.",
            "Point the camera at this code.",
        ]
    }
}

/// QR generation.
///
/// **Correction level L, not M, and the reason is capacity rather than preference.**
/// A plan code is base64url, which forces QR byte mode, and byte mode at level M tops
/// out around 2,350 characters. A typical rendered plan is ~2,560 — measured, not
/// estimated — so `CIQRCodeGenerator` returned nil for ordinary plans and the handoff
/// quietly fell back to the paste code. Nobody would have reported that as a bug; it
/// just looks like the QR "didn't work today". Level L holds ~2,950 in byte mode, which
/// clears a real plan with room left.
///
/// The trade is real but small: L tolerates ~7% damage against M's ~15%. This code is
/// read off a bright screen from a few inches away, seconds after it appears — it is not
/// printed, folded, or handled. `PlanCodeCapacityTests` pins both the size and the fact
/// that generation actually succeeds, so a future change that pushes past L fails loudly
/// instead of silently degrading.
enum QRCode {
    static func image(for string: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "L"
        guard let output = filter.outputImage else { return nil }
        // Scaled at the CoreImage stage, before rasterising: scaling the small output
        // up in the view would interpolate the modules into mush.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

#if DEBUG
#Preview("Handoff") {
    let draft = ClinicPreviewFixture.draft()
    let plan = try! ContinuityPlanRendering.render(draft)
    return PlanHandoffView(plan: plan, code: try! ContinuityPlanRendering.code(for: plan))
}
#endif
