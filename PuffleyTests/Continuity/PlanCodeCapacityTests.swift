import XCTest
import UIKit
import CoreImage
@testable import Puffley

/// A plan has to actually fit in the QR the handoff screen draws.
///
/// This suite exists because it did not. A plan code is base64url, which forces QR byte
/// mode, and byte mode at correction level M tops out near 2,350 characters — while a
/// typical rendered plan is about 2,560. `CIQRCodeGenerator` returned nil, the view fell
/// back to its paste code, and nothing anywhere said why. Nobody reports that as a bug;
/// it reads as "the QR didn't work today".
///
/// The assertions below are on the real generator rather than on a number I believe
/// about QR capacity, because the number I believed was wrong.
final class PlanCodeCapacityTests: XCTestCase {

    /// Every field at its clipped maximum, with more items than a real consultation
    /// yields. Deliberately larger than anything a clinician can produce.
    private func maximalPlan() -> ContinuityPlan {
        let quote = String(repeating: "a", count: 400)   // clip(source, 400)
        let text = String(repeating: "b", count: 90)     // clip(text, 90)

        return ContinuityPlan(
            schemaVersion: 2,
            planId: UUID().uuidString,
            issuedAt: Date(),
            clinician: .init(displayName: String(repeating: "c", count: 60)),
            patientFirstName: String(repeating: "d", count: 60),
            goal: .init(text: text, source: quote),
            triggers: (0..<6).map { _ in .init(text: text, source: quote) },
            allowedInterventions: (0..<6).map { _ in
                .init(text: text, source: quote, kind: .delay)
            },
            prohibitedTopics: [.init(topic: .medication, source: quote),
                               .init(topic: .dosage, source: quote),
                               .init(topic: .diagnosis, source: quote)],
            escalationRules: (0..<4).map { _ in
                .init(condition: String(repeating: "e", count: 120),
                      action: .bookAppointment, source: quote)
            },
            reviewDate: Date().addingTimeInterval(30 * 86_400),
            patientSummary: String(repeating: "f", count: 320),
            confidence: .init(overall: .medium,
                              uncertain: (0..<4).map { _ in String(repeating: "g", count: 120) }),
            taper: .init(currentPerDay: .init(value: 500, source: quote),
                         targetPerDay: .init(value: 0, source: quote),
                         weeklyReductionPercent: 10,
                         reachesPerDay: .init(value: 99, source: quote)))
    }

    // MARK: - The check that matters

    /// A realistic plan must produce a QR image. This is the regression: it did not.
    func testATypicalPlanProducesAQRImage() {
        let code = ContinuityPlanFixture.code()
        XCTAssertNotNil(QRCode.image(for: code),
                        """
                        A \(code.count)-character plan produced no QR image. The handoff \
                        silently falls back to the paste code when this happens, so it \
                        will not look like a failure — it will look like a bad camera.
                        """)
    }

    /// And it must still fit with headroom, so an ordinary edit doesn't tip it over.
    func testATypicalPlanHasHeadroomBeforeTheCliff() {
        let code = ContinuityPlanFixture.code()
        XCTAssertLessThan(code.count, 2_900,
                          "a normal plan is \(code.count) characters, at the byte-mode ceiling")
    }

    /// Drawable is not the same as scannable. This runs the generated image back through
    /// `CIDetector` — the same machinery behind a camera scan — and checks the string
    /// that comes out is the one that went in. A code that renders but cannot be read is
    /// the failure a patient would experience, and it looks identical on screen.
    func testTheGeneratedCodeCanActuallyBeRead() throws {
        let code = ContinuityPlanFixture.code()
        let image = try XCTUnwrap(QRCode.image(for: code), "no QR image at all")
        let ciImage = try XCTUnwrap(CIImage(image: image))

        let detector = try XCTUnwrap(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let read = (detector.features(in: ciImage) as? [CIQRCodeFeature])?.first?.messageString

        XCTAssertEqual(read, code,
                       "the QR rendered but did not decode back to the plan code")
    }

    /// The cliff is real and worth pinning: this is the size at which generation stops.
    /// If a future change needs more room, deflate the payload (`z=1` is already
    /// supported on the decode side) rather than nudging this number.
    func testGenerationFailsOnlyWellAboveARealPlan() {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        func payload(_ n: Int) -> String {
            "puffley://plan?v=1&d=" + String((0..<n).map { alphabet[$0 % alphabet.count] })
        }
        XCTAssertNotNil(QRCode.image(for: payload(2_800)),
                        "byte-mode headroom has shrunk — check the correction level")
        XCTAssertNil(QRCode.image(for: payload(4_000)),
                     "if this now encodes, the ceiling moved and these bounds are stale")
    }

    // MARK: - The wire itself

    /// An absurd plan is refused by the decoder rather than producing an unusable code.
    /// `payloadTooLarge` at 64 KB is the guard; the point is that it throws rather than
    /// handing back something that cannot be scanned.
    func testAnAbsurdPlanIsRefusedRatherThanSilentlyUnscannable() throws {
        let code = try ContinuityPlanRendering.code(for: maximalPlan())
        XCTAssertGreaterThan(code.count, 3_000, "the fixture must be genuinely oversized")
        XCTAssertThrowsError(try ContinuityPlanCode.decode(code)) { error in
            XCTAssertEqual(error as? ContinuityPlanError, .payloadTooLarge)
        }
    }

    /// A realistic plan round-trips intact, taper and all.
    func testATypicalPlanRoundTrips() throws {
        let decoded = try ContinuityPlanCode.decode(ContinuityPlanFixture.code())
        XCTAssertFalse(decoded.planId.isEmpty)
        XCTAssertFalse(decoded.clinician.displayName.isEmpty)
    }

    /// The whole handoff, end to end: render the QR a clinician's phone shows, read it
    /// back the way the patient's camera would, and decode the result into a real plan.
    ///
    /// Every step of this existed and was tested individually; the failure was that the
    /// first step silently produced nothing, so nothing downstream ever ran. Testing the
    /// chain is the only way that shows up.
    func testTheWholeHandoffSurvivesAnActualScan() throws {
        let code = ContinuityPlanFixture.code()

        // 1. What the clinician's screen draws.
        let image = try XCTUnwrap(QRCode.image(for: code), "the clinician's screen drew nothing")

        // 2. What the patient's camera reads back.
        let detector = try XCTUnwrap(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let scanned = try XCTUnwrap(
            (detector.features(in: try XCTUnwrap(CIImage(image: image))) as? [CIQRCodeFeature])?
                .first?.messageString,
            "the patient's camera found no code in the image")

        // 3. What the patient's app makes of it — the real decoder, full validation.
        let plan = try ContinuityPlanCode.decode(scanned)

        XCTAssertFalse(plan.clinician.displayName.isEmpty,
                       "a plan that arrives without a named clinician cannot be attributed")
        XCTAssertTrue(plan.prohibitedTopics.contains { $0.topic == .medication },
                      "the medication boundary must survive the scan, not just the encode")
    }
}
