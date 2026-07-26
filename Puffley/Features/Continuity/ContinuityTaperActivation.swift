import Foundation

/// Turn an approved Continuity Plan into the taper the app actually **runs** on.
///
/// This closes the gap that made the whole consultation feel decorative. Approving a plan
/// wrote the plan document and the recovery goal, and every surface that *displays* the
/// clinician's numbers started showing them — but `OnboardingStore`, which holds the
/// `TaperPlan` that Today's "puffs left" and every daily target are computed from, was
/// never written. So a clinician could say "you're on fifteen, let's get you under five"
/// and the app would keep running the 60-a-day baseline from onboarding. The numbers on
/// screen agreed with the clinician; the behaviour did not.
///
/// The one previous route from a plan into the taper was onboarding pre-fill, which only
/// helps someone who has not onboarded yet. An existing user — which is everyone in a
/// demo, and everyone in real life after their first week — got nothing.
///
/// ## What is deliberately NOT changed
///
/// **The floor.** `floorTarget` stays at the app's own value. A clinician's target is
/// where the taper is *heading*; the floor is where the curve stops descending, and
/// letting a spoken target drive it to 0 would have the app compute "0 puffs allowed
/// today" for someone still cutting down. When the target is 0 — a genuine "quit
/// entirely" — that intent is carried by `RecoveryGoal`, which is the thing that says so
/// in words, not by a daily arithmetic limit that can only ever be failed.
///
/// **The pace, when the clinician didn't set one.** No spoken rate means the patient's
/// existing pace is left exactly as it is. Substituting a default here would be inventing
/// a clinical decision, which is the failure the whole grounding apparatus exists to
/// prevent.
public enum ContinuityTaperActivation {

    /// The taper a plan asks for, or `nil` if it asks for nothing.
    ///
    /// `nil` covers three real cases and they are all "change nothing": no plan, a plan
    /// with no taper (the clinician discussed triggers but no numbers), or a plan whose
    /// clinician cannot be named — the same bar `ContinuityAuthority` applies everywhere
    /// else, because an unattributable plan may not move the app's behaviour.
    public static func plan(from continuityPlan: ContinuityPlan?,
                            existing: TaperPlan?,
                            now: Date = Date()) -> TaperPlan? {
        guard let continuityPlan,
              let taper = continuityPlan.taper,
              ContinuityAuthority.clinicianName(plan: continuityPlan) != nil
        else { return nil }

        // The clinician's current-per-day becomes the anchor, dated now: the taper starts
        // descending from where the patient actually is today, not from where onboarding
        // guessed they were weeks ago.
        let anchor = Double(taper.currentPerDay.value)

        // A spoken rate wins. Absent one, keep what the patient already had — and only
        // fall back to the app default when there is nothing to keep, which is the
        // fresh-install case.
        let rate = taper.weeklyReductionPercent
            .flatMap(TaperPace.matching(percent:))?.weeklyReductionRate
            ?? existing?.weeklyReductionRate
            ?? TaperPace.steady.weeklyReductionRate

        // 1 matches what `OnboardingState.complete()` writes — the floor belongs to the
        // app, not to the consultation, so it is preserved or defaulted, never derived
        // from anything the clinician said.
        return TaperPlan(anchorValue: anchor,
                         anchorDate: now,
                         weeklyReductionRate: rate,
                         floorTarget: existing?.floorTarget ?? 1)
    }

    /// The baseline and pace to persist alongside the plan, so Settings and any later
    /// onboarding read back what the clinician agreed rather than the old guess.
    ///
    /// `existingRate` is the patient's current `weeklyReductionRate` — the store keeps a
    /// rate rather than a `TaperPace`, so it is matched back to the nearest pace here.
    public static func baselineAndPace(from continuityPlan: ContinuityPlan?,
                                       existingRate: Double?) -> (baseline: Int, pace: TaperPace)? {
        guard let continuityPlan,
              let taper = continuityPlan.taper,
              ContinuityAuthority.clinicianName(plan: continuityPlan) != nil
        else { return nil }

        let pace = taper.weeklyReductionPercent.flatMap(TaperPace.matching(percent:))
            ?? existingRate.flatMap { rate in
                TaperPace.allCases.first { $0.weeklyReductionRate == rate }
            }
            ?? .steady
        return (taper.currentPerDay.value, pace)
    }
}
