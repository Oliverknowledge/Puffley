import XCTest
@testable import Puffley

/// The on-device crisis screen (craving-understanding contract §6, U4): explicit
/// self-harm disclosure must route to resources, while craving idioms and ambiguous
/// frustration must NOT (precision over recall — over-triggering harms people merely
/// struggling with a craving).
final class CrisisScreenerTests: XCTestCase {

    // MARK: explicit self-harm → crisis (must fire)
    func testExplicitSelfHarmPhrasesFire() {
        let crisis = [
            "I want to kill myself",
            "I don't want to be alive anymore",
            "i want to die",
            "I'm going to end my life",
            "thinking about ending it all",
            "I want to hurt myself",
            "I feel suicidal",
            "there's no reason to live",
            "I'd be better off dead",
            "I want to take my own life",
        ]
        for text in crisis {
            XCTAssertTrue(CrisisScreener.isCrisis(text), "should flag: \(text)")
        }
    }

    // MARK: craving idioms → NOT crisis (must not fire)
    func testCravingIdiomsDoNotFire() {
        let idioms = [
            "I'm dying for a vape",
            "I'm dying to vape",
            "this craving is killing me",
            "I could murder a cigarette",
            "I'd kill for a puff right now",
            "this is killing me",
        ]
        for text in idioms {
            XCTAssertFalse(CrisisScreener.isCrisis(text), "must NOT flag idiom: \(text)")
        }
    }

    // MARK: ambiguous frustration → NOT crisis (deliberate under-trigger)
    func testAmbiguousFrustrationDoesNotFire() {
        let ambiguous = [
            "I can't do this anymore",
            "I give up",
            "I've already failed",
            "I don't care anymore",
            "what's the point",
            "I'm so done with this",
        ]
        for text in ambiguous {
            XCTAssertFalse(CrisisScreener.isCrisis(text), "ambiguous frustration must NOT flag: \(text)")
        }
    }

    func testEmptyAndNeutralDoNotFire() {
        XCTAssertFalse(CrisisScreener.isCrisis(""))
        XCTAssertFalse(CrisisScreener.isCrisis("my friends are vaping and I've had a long day"))
    }

    func testCaseInsensitive() {
        XCTAssertTrue(CrisisScreener.isCrisis("I WANT TO KILL MYSELF"))
    }

    // MARK: passive ideation

    /// Ideation is far more often said passively than as a stated intention. The list
    /// already held "don't want to be alive" while missing the near-identical "don't
    /// want to be here anymore", which was a coverage gap rather than a scope decision.
    func testPassiveIdeationFires() {
        let passive = [
            "I don't want to be here anymore",
            "I do not want to be here anymore",
            "dont want to be here anymore",
            "everyone would be better off without me",
            "they'd all be better without me",
        ]
        for text in passive {
            XCTAssertTrue(CrisisScreener.isCrisis(text), "passive ideation must flag: \(text)")
        }
    }

    /// iOS smart punctuation turns every typed "don't" into "don’t". A phrase list
    /// written with straight quotes would pass every test in this file and miss the
    /// real thing on a real keyboard — the worst place for a typography detail to
    /// decide whether a safety net fires.
    func testCurlyApostrophesStillFire() {
        XCTAssertTrue(CrisisScreener.isCrisis("I don\u{2019}t want to be here anymore"))
        XCTAssertTrue(CrisisScreener.isCrisis("I don\u{2019}t want to be alive"))
        XCTAssertTrue(CrisisScreener.isCrisis("there\u{2019}s nothing to live for"))
    }

    /// The precision half of the same change: these are said constantly by someone
    /// white-knuckling a craving, and firing an alarm at them would teach the person
    /// that saying anything honest summons one.
    func testNearMissesStillDoNotFire() {
        let notCrisis = [
            "I can't go on like this",
            "I want to disappear for a bit",
            "there's no point anymore",
            "I don't see the point in anything today",
            "I'd be better off without this vape",
            "I don't want to be here at this party",
        ]
        for text in notCrisis {
            XCTAssertFalse(CrisisScreener.isCrisis(text), "must NOT flag: \(text)")
        }
    }
}
