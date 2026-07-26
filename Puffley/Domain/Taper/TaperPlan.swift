import Foundation

/// The immutable anchor a taper curve is evaluated against.
///
/// `anchorValue` lives in the continuous (`Double`) domain and is never
/// assigned a rendered integer — rounding happens only at display time in
/// `TaperCurve`. `anchorDate` is the onboarding day itself (R-1, iteration
/// 2 final), which is what makes `curveTarget(onboardingDay) == baseline`
/// hold by construction rather than by a clamp.
///
/// Under Option A (R-1c), Phase 2 writes this exactly once, at onboarding
/// completion. No reflection or confirmation path may mutate it.
public struct TaperPlan: Equatable, Sendable {
    public let anchorValue: Double
    public let anchorDate: Date
    public let weeklyReductionRate: Double
    public let floorTarget: Int

    public init(anchorValue: Double, anchorDate: Date, weeklyReductionRate: Double, floorTarget: Int) {
        self.anchorValue = anchorValue
        self.anchorDate = anchorDate
        self.weeklyReductionRate = weeklyReductionRate
        self.floorTarget = floorTarget
    }
}
