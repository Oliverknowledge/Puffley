import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// `PuffleyLoadStage` / `PuffleyLoadMascot` — the Today screen's six-step
/// "how heavy is today" cloud (ui-spec §7, "The Today load cloud").
final class LoadMascotTests: XCTestCase {

    // MARK: Stage set

    func testSixStagesInAscendingOrder() {
        XCTAssertEqual(PuffleyLoadStage.allCases.count, 6)
        XCTAssertEqual(PuffleyLoadStage.allCases.map(\.rawValue), [0, 1, 2, 3, 4, 5])
    }

    // MARK: Thresholds

    func testNothingLoggedIsClear() {
        XCTAssertEqual(PuffleyLoadStage.forCount(0, target: 20), .clear)
        XCTAssertEqual(PuffleyLoadStage.forCount(0, target: 1), .clear)
    }

    /// The documented quarter/half/three-quarter boundaries, checked on both
    /// sides so an off-by-one in the integer arithmetic can't hide.
    func testQuarterBoundaries() {
        // target 20: light < 5, gathering < 10, heavy < 15, laden < 20
        XCTAssertEqual(PuffleyLoadStage.forCount(1, target: 20), .light)
        XCTAssertEqual(PuffleyLoadStage.forCount(4, target: 20), .light)
        XCTAssertEqual(PuffleyLoadStage.forCount(5, target: 20), .gathering)
        XCTAssertEqual(PuffleyLoadStage.forCount(9, target: 20), .gathering)
        XCTAssertEqual(PuffleyLoadStage.forCount(10, target: 20), .heavy)
        XCTAssertEqual(PuffleyLoadStage.forCount(14, target: 20), .heavy)
        XCTAssertEqual(PuffleyLoadStage.forCount(15, target: 20), .laden)
        XCTAssertEqual(PuffleyLoadStage.forCount(19, target: 20), .laden)
    }

    func testAtLimitAndOverLimitAreBothFull() {
        XCTAssertEqual(PuffleyLoadStage.forCount(20, target: 20), .full)
        XCTAssertEqual(PuffleyLoadStage.forCount(21, target: 20), .full)
        XCTAssertEqual(PuffleyLoadStage.forCount(200, target: 20), .full,
                       "Far over the limit is still just .full — there is nothing heavier to draw")
    }

    /// The ramp must never run backwards as the day accumulates: every
    /// additional puff leaves the stage the same or heavier. This is the
    /// property the whole feature rests on.
    func testStageIsMonotonicInCount() {
        for target in [1, 3, 7, 20, 50, 137] {
            var previous = PuffleyLoadStage.clear
            for count in 0...(target * 2) {
                let stage = PuffleyLoadStage.forCount(count, target: target)
                XCTAssertGreaterThanOrEqual(
                    stage, previous,
                    "Stage went backwards at count \(count) of target \(target)")
                previous = stage
            }
        }
    }

    /// Small targets can't express all six stages — the boundaries collapse.
    /// What matters is that they stay ordered and in range, not that every
    /// stage is reachable.
    func testSmallTargetsDegradeWithoutTrapping() {
        XCTAssertEqual(PuffleyLoadStage.forCount(0, target: 1), .clear)
        XCTAssertEqual(PuffleyLoadStage.forCount(1, target: 1), .full)
        XCTAssertEqual(PuffleyLoadStage.forCount(1, target: 2), .heavy)
        XCTAssertEqual(PuffleyLoadStage.forCount(2, target: 2), .full)
    }

    /// `TodayState` cannot produce these, but the mapping is total anyway —
    /// a nonsensical input must pick an endpoint, not crash.
    func testDegenerateInputsClampRatherThanTrap() {
        XCTAssertEqual(PuffleyLoadStage.forCount(-3, target: 20), .clear)
        XCTAssertEqual(PuffleyLoadStage.forCount(0, target: 0), .clear)
        XCTAssertEqual(PuffleyLoadStage.forCount(5, target: 0), .full)
        XCTAssertEqual(PuffleyLoadStage.forCount(5, target: -20), .full)
    }

    // MARK: Assets

    /// Derives the asset name exactly as `PuffleyLoadMascot` does internally
    /// and confirms each resolves in the app bundle — catching a missing or
    /// misnamed imageset that would otherwise surface only as a blank cloud
    /// at runtime. (Same rationale as `MascotTests`' bundle check.)
    func testAllSixStageAssetsResolveInBundle() {
        for stage in PuffleyLoadStage.allCases {
            let assetName = "MascotLoad\(stage.rawValue)"
            XCTAssertNotNil(UIImage(named: assetName),
                            "Expected an imageset named '\(assetName)' for stage .\(stage)")
        }
    }

    /// The six imagesets must share one canvas so the cross-fade doesn't jump
    /// and the layout below the cloud never reflows. `PuffleyLoadMascot` fixes
    /// its frame to a hard-coded aspect ratio, so a re-exported asset at a
    /// different size would silently letterbox — this catches that.
    func testAllStageAssetsShareOneCanvasSize() {
        let sizes = PuffleyLoadStage.allCases.compactMap {
            UIImage(named: "MascotLoad\($0.rawValue)")?.size
        }
        XCTAssertEqual(sizes.count, PuffleyLoadStage.allCases.count)
        XCTAssertEqual(Set(sizes.map(\.width)).count, 1, "All stages must share one canvas width")
        XCTAssertEqual(Set(sizes.map(\.height)).count, 1, "All stages must share one canvas height")

        if let size = sizes.first {
            XCTAssertEqual(size.width / size.height, 600.0 / 375.0, accuracy: 0.01,
                           "Canvas aspect must match the ratio PuffleyLoadMascot frames to")
        }
    }

    // MARK: Component

    @MainActor
    func testLoadMascotHostsWithoutCrashing() {
        for stage in PuffleyLoadStage.allCases {
            let host = UIHostingController(rootView: PuffleyLoadMascot(stage, width: 200))
            host.view.frame = CGRect(x: 0, y: 0, width: 200, height: 125)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view)
        }
    }

    // MARK: Today wiring

    /// The Today screen's cloud must track the *count*, not the coarse
    /// `TodayStatus` — the point of the ramp is that it moves through the day
    /// rather than only at the near-limit and over-limit thresholds.
    @MainActor
    func testTodayPreviewStatesMapToDistinctStages() {
        let normal = TodayState.preview(status: .normal, target: 20).snapshot
        let near = TodayState.preview(status: .nearLimit, target: 20).snapshot
        let over = TodayState.preview(status: .overLimit, target: 20).snapshot

        XCTAssertEqual(PuffleyLoadStage.forCount(normal.count, target: normal.target), .gathering)
        XCTAssertEqual(PuffleyLoadStage.forCount(near.count, target: near.target), .laden)
        XCTAssertEqual(PuffleyLoadStage.forCount(over.count, target: over.target), .full)
    }
}
