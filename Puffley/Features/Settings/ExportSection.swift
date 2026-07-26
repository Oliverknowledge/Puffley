import SwiftUI

/// The Export section of Settings (`docs/ui-spec.md` §8.8). A single action
/// builds the export bundle through the injected `ExportService` and hands
/// the resulting JSON + CSV files to the system share sheet.
///
/// Failure — a `nil` service or a thrown error — renders as a calm inline
/// line, never a crash or an alert. `Palette.inkSecondary` only: no punitive
/// red, matching the "no alarm colour" rule everywhere else data actions can
/// fail (`docs/phase-7-api-contract.md` §5).
public struct ExportSection: View {
    private let makeExport: () -> ExportService?

    @State private var isExporting = false
    @State private var exportedFiles: ExportedFiles?
    @State private var errorMessage: String?

    public init(makeExport: @escaping () -> ExportService?) {
        self.makeExport = makeExport
    }

    public var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                HStack(alignment: .center, spacing: Space.s3) {
                    icon
                    Text("Your recovery passport")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("Everything Puffley has recorded — what you logged, the moments that were hardest, and what actually helped. Take it to a new clinic and they start knowing your history, not from scratch.")
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                PrimaryButton("Share my passport", isEnabled: !isExporting, action: exportTapped)

                if let errorMessage {
                    Text(errorMessage)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }

                // The ownership claim, stated where the sharing happens. It is the
                // difference between a record a clinic holds about someone and a
                // record they hold about themselves — which is the whole point of
                // framing this as a passport rather than an export.
                Text("It's yours. It stays on this device until you share it, and it goes with you if you change clinic.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $exportedFiles) { files in
            ShareSheet(items: files.urls)
        }
    }

    /// The section's consistent v2 icon treatment (ui-spec-v2 §4): an SF Symbol
    /// centred in a `primaryTint` rounded square, so the grouped card reads with
    /// the same quiet iconography as the rest of the redesigned app.
    private var icon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(Typo.headline)
            .foregroundStyle(Palette.primary)
            .frame(width: 40, height: 40)
            .background(
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .fill(Palette.primaryTint)
            )
            .accessibilityHidden(true)
    }

    private func exportTapped() {
        PuffleyHaptic.commit.perform()
        errorMessage = nil
        guard let service = makeExport() else {
            errorMessage = "Export isn't available right now. Please try again."
            return
        }
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let urls = try service.exportAll()
                exportedFiles = ExportedFiles(urls: urls)
            } catch {
                errorMessage = "Export couldn't be completed. Please try again."
            }
        }
    }
}

/// `.sheet(item:)` identity wrapper — `[URL]` alone has no stable identity.
private struct ExportedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

#Preview("ExportSection — default") {
    ExportSection(makeExport: { nil })
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ExportSection — Dynamic Type accessibility5") {
    ExportSection(makeExport: { nil })
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility5)
}
