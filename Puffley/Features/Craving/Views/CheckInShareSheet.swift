import SwiftUI
import UIKit

/// Accountability v1 — the system Share Sheet, prefilled and non-punitive
/// (craving-recommendation contract §9, C5/M3). "❤️ Ask a friend" hands a short,
/// gentle check-in string to `UIActivityViewController`; the user picks
/// Messages / WhatsApp / etc. Puffley sends nothing itself — no contacts, no
/// backend, no chat surface — so it composes fully offline (delivery is the
/// messaging app's job).
public struct CheckInShareSheet: UIViewControllerRepresentable {

    /// The prefilled message. Deliberately soft and non-punitive: it names a hard
    /// moment and asks for a light touch, never mentions vaping, cravings, a lapse,
    /// or anything shaming.
    public static let defaultMessage = "Having a tough moment — just checking in. Could you say hi?"

    public let message: String

    public init(message: String = CheckInShareSheet.defaultMessage) {
        self.message = message
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [message], applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
