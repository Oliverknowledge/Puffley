import XCTest
@testable import Puffley

/// The Passport as text, for a clinician to read across a desk.
///
/// The risk this suite exists to hold is not formatting. It is that a text summary
/// pasted into a consultation note stops looking like an app screen and starts looking
/// like a record — so it must carry every number the card carries, no number the card
/// does not, and the line that says these are the patient's own reports rather than a
/// measurement.
final class PassportClinicianSummaryTests: XCTestCase {

    private func snapshot(facts: [PassportFact],
                          headline: String = "You're cutting down gradually — 14 days in.",
                          reading: String? = nil) -> PassportSnapshot {
        PassportSnapshot(headline: headline,
                         facts: facts,
                         attribution: PassportCopy.attribution,
                         emptyBody: facts.isEmpty ? "Log a few days first." : nil,
                         reading: reading,
                         method: PassportCopy.method)
    }

    private func fact(_ kind: PassportFactKind,
                      label: String, value: String, detail: String? = nil) -> PassportFact {
        PassportFact(kind: kind, label: label, value: value,
                     detail: detail, expanded: "\(label): \(value)")
    }

    // MARK: - What it must contain

    /// Every fact on the card appears in the text, label and value together.
    func testEveryFactOnTheCardIsInTheText() throws {
        let summary = try XCTUnwrap(PassportClinicianSummary.text(from: snapshot(facts: [
            fact(.dailyLevel, label: "Puffs a day", value: "About 47",
                 detail: "Your starting number was 60 puffs a day."),
            fact(.hardestMoment, label: "Hardest moments", value: "Drinking"),
            fact(.clinicianPlan, label: "Dr Amara Chen agreed", value: "5 a day"),
        ])))

        XCTAssertTrue(summary.contains("Puffs a day: About 47"))
        XCTAssertTrue(summary.contains("Your starting number was 60 puffs a day."))
        XCTAssertTrue(summary.contains("Hardest moments: Drinking"))
        XCTAssertTrue(summary.contains("Dr Amara Chen agreed: 5 a day"),
                      "the clinician's own agreed number must survive into the note")
    }

    /// The provenance line is not optional. Without it the text reads as a clinical
    /// measurement, which is the one thing this app never claims.
    func testItAlwaysSaysTheNumbersAreSelfReported() throws {
        let summary = try XCTUnwrap(PassportClinicianSummary.text(from: snapshot(facts: [
            fact(.dailyLevel, label: "Puffs a day", value: "About 47"),
        ])))

        XCTAssertTrue(summary.contains(PassportCopy.attribution))
        XCTAssertTrue(summary.lowercased().contains("not a clinical measurement"),
                      "a note pasted into a record must say what kind of data this is")
        XCTAssertTrue(summary.contains("Generated"),
                      "undated numbers in a record are worse than none")
    }

    /// Claude's reading is carried, and labelled as a reading rather than a finding.
    func testAReadingIsLabelledAsAReading() throws {
        let summary = try XCTUnwrap(PassportClinicianSummary.text(from: snapshot(
            facts: [fact(.dailyLevel, label: "Puffs a day", value: "About 47")],
            reading: "Most of the recorded moments were work-related.")))

        XCTAssertTrue(summary.contains("What Puffley noticed:"),
                      "an AI reading must not be presented as a counted fact")
        XCTAssertTrue(summary.contains("Most of the recorded moments were work-related."))
    }

    // MARK: - What it must not do

    /// Nothing to summarise means no summary. An empty note pasted into a record implies
    /// a finding of "nothing", which is not the same as "not enough logged yet".
    func testAnEmptyPassportProducesNoText() {
        XCTAssertNil(PassportClinicianSummary.text(from: snapshot(facts: [])))
    }

    /// It invents no number. Every digit in the text must come from a fact.
    func testItAddsNoNumberOfItsOwn() throws {
        let summary = try XCTUnwrap(PassportClinicianSummary.text(from: snapshot(
            facts: [fact(.hardestMoment, label: "Hardest moments", value: "Drinking")],
            headline: "You're cutting down gradually.")))

        // Only the generated timestamp may carry digits beyond the facts, so strip it.
        let body = summary
            .split(separator: "\n")
            .filter { !$0.hasPrefix("Generated") }
            .joined(separator: "\n")
        XCTAssertFalse(body.contains(where: \.isNumber),
                       "no fact carried a number, so the summary must not either: \(body)")
    }

    /// The copy button's own labels stay honest — "for my clinician", not "medical report".
    func testTheButtonDoesNotOverclaimWhatItProduces() {
        for text in [RecoveryPassportCard.Copy.copy,
                     RecoveryPassportCard.Copy.copied,
                     RecoveryPassportCard.Copy.copyAccessibility] {
            let lower = text.lowercased()
            for overclaim in ["medical report", "diagnos", "assessment"] {
                XCTAssertFalse(lower.contains(overclaim),
                               "\"\(text)\" promises more than a copied summary")
            }
        }
    }
}
