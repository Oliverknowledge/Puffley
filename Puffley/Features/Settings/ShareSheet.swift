import SwiftUI
import UIKit

/// Wraps `UIActivityViewController` so the exported JSON + CSV files can be
/// handed to the system share sheet. No completion side effects — dismissal
/// is owned by SwiftUI's `.sheet`.
///
/// See `docs/phase-7-api-contract.md` §5.
public struct ShareSheet: UIViewControllerRepresentable {
    public let items: [URL]

    public init(items: [URL]) {
        self.items = items
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
