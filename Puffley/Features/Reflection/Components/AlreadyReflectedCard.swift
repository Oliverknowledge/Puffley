import SwiftUI

/// The calm terminal state once `ReflectionState.alreadyReflectedToday` is
/// true — no second submission control, no re-tally of the day, nothing to
/// tap. Reflection is once-per-calendar-day and skippable (contract rule 7);
/// this view is what "done, nothing more to do" looks like.
struct AlreadyReflectedCard: View {
    var body: some View {
        BaseCard {
            VStack(spacing: Space.s2) {
                Text("You've reflected today")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                Text("Come back tomorrow to set the next number.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

#Preview("AlreadyReflectedCard") {
    AlreadyReflectedCard()
        .padding(Space.s5)
        .background(Palette.canvas)
}
