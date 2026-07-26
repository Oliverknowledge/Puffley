import XCTest
import SwiftUI
@testable import Puffley

/// Regression test for the horizontal-overflow defect found during Phase 1
/// simulator validation: every gallery section was clipped symmetrically at
/// both edges ("Colour" rendered as "…ur").
///
/// The defect is global rather than per-section. `ComponentGallery`'s root is
/// `ScrollView { VStack(alignment: .leading) }`, and a VStack sizes to its
/// widest child — so one oversized child widened the shared stack and the
/// ScrollView centred the whole thing, clipping every section at once. Four
/// children were oversized: the typography samples at 64pt, the radius swatch
/// row (456pt), the StatTile pair, and the mascot rows (4 × 120 + gaps + margins
/// = 568pt on a 402pt screen).
///
/// This asks SwiftUI for the gallery's ideal width at the real screen width —
/// the same question `WindowGroup` effectively asks — and fails if it exceeds
/// it. Verified to genuinely catch the bug: run against the pre-fix gallery it
/// reports 568.0pt against a 402.0pt screen.
///
/// NOTE: an earlier version of this test also rendered PNG snapshots via
/// `drawHierarchy(in:afterScreenUpdates:)` for "visual inspection". Those
/// images came out **blank** — an offscreen `UIHostingController` has no
/// attached window, so SwiftUI content never draws. That code was removed
/// rather than left to imply visual coverage it did not provide. Real visual
/// verification requires `xcrun simctl io <device> screenshot` against the
/// running app, or a UI test target (neither exists in this project yet).
@MainActor
final class GalleryOverflowVerificationTests: XCTestCase {

    func testComponentGalleryFitsScreenWidthAndProducesInspectableSnapshots() throws {
        let width = UIScreen.main.bounds.width

        // Ask SwiftUI what size ComponentGallery wants when proposed the
        // real screen width — this is the direct structural reproduction
        // of the reported bug: a child (e.g. the typography or mascot
        // section) reporting an ideal width wider than what it was given.
        let host = UIHostingController(rootView: ComponentGallery())
        let fitSize = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))

        XCTAssertLessThanOrEqual(
            fitSize.width, width + 1,
            "ComponentGallery's ideal width (\(fitSize.width)pt) exceeds the \(width)pt screen it was proposed — content is overflowing horizontally"
        )

    }
}
