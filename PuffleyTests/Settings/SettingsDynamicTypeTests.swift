import XCTest
import SwiftUI
@testable import Puffley

/// `docs/phase-7-api-contract.md` §5 / §7 requires the Settings screen to be
/// usable at Dynamic Type accessibility sizes with no horizontal overflow.
/// Same `UIHostingController.sizeThatFits(in:)` technique as
/// `OnboardingDynamicTypeTests`: at both the largest standard size
/// (`.xxxLarge`) and the largest accessibility size (`.accessibility5`), the
/// screen must still fit the 320pt width of an iPhone SE. Vertical growth is
/// expected and absorbed by the view's own `ScrollView`; unbounded *width*
/// growth is the defect.
///
/// `makeExport` returns nil throughout — this is a layout test, and the
/// Export section renders identically regardless of whether a service exists.
@MainActor
final class SettingsDynamicTypeTests: XCTestCase {

    private let width: CGFloat = 320

    private func assertFitsAtXXL(_ view: some View, name: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        for size: DynamicTypeSize in [.xxxLarge, .accessibility5] {
            let host = UIHostingController(rootView: AnyView(view.environment(\.dynamicTypeSize, size)))
            let fitSize = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
            XCTAssertLessThanOrEqual(
                fitSize.width, width + 1,
                "\(name) at \(size): ideal width (\(fitSize.width)pt) exceeds the \(width)pt it was proposed",
                file: file, line: line
            )
        }
    }

    func testSettingsFitsAtXXL() {
        assertFitsAtXXL(SettingsView(makeExport: { nil }), name: "Settings")
    }
}
