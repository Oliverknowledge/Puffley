import SwiftUI

/// "Replay this moment" (craving-replay contract §8). A calm vertical
/// reconstruction of a closed craving: what led up to it (when Claude
/// contributed), the craving itself, the move used, and the outcome — every
/// event provenance-tagged so a recorded fact, the person's own words, and
/// Claude's cautious reading are never visually blurred (P-R4).
///
/// This view computes and invents nothing: every sentence, label, and hedge
/// comes from `ReplayCopy` or the `Craving` record via `ReplayState`. It only
/// lays the reconstruction out, screens for crisis first (P-R8), and offers
/// quiet edit/remove/prepare affordances that call straight back into `state`.
struct ReplayView: View {
    @Bindable var state: ReplayState

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            if state.showCrisisResources {
                ReplayCrisisResourceView(state: state)
            } else if state.isLoading {
                loadingView
            } else if !state.isSufficient {
                insufficientView
            } else {
                timelineView
            }
        }
        .onAppear { appeared = true }
        .task {
            // Guard so a state seeded by `ReplayState.preview(_:)` (already
            // populated) is never clobbered — a state that hasn't loaded yet is
            // the one, distinctive combination of its declared defaults:
            // no events AND still `isSufficient == true`. Any real `load()`
            // result — sufficient with events, or the honest insufficient
            // empty state — never matches both at once.
            if state.events.isEmpty && state.isSufficient {
                state.load()
            }
        }
    }

    // MARK: Loading (contract §8 step 3)

    private var loadingView: some View {
        VStack(spacing: Space.s3) {
            SwiftUI.ProgressView()
                .tint(Palette.primary)
            Text("Reconstructing this moment…")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reconstructing this moment")
    }

    // MARK: Insufficient (contract §4/§7/§8 step 4) — honest, no fabrication

    private var insufficientView: some View {
        ScrollView {
            VStack(spacing: Space.s3) {
                Spacer(minLength: Space.s7)
                Text(ReplayCopy.insufficientLine)
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ReplayCopy.insufficientDetail)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Space.s5)
            .frame(maxWidth: .infinity)
            .pageEntrance(appeared)
        }
    }

    // MARK: Timeline (contract §8 step 5)

    private var orderedEvents: [CravingReplayEvent] {
        state.events.sorted { $0.order < $1.order }
    }

    private var timelineView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s6) {
                Text(ReplayCopy.title)
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: Space.s4) {
                    ForEach(Array(orderedEvents.enumerated()), id: \.element.id) { index, event in
                        ReplayEventRow(
                            event: event,
                            isLast: index == orderedEvents.count - 1,
                            canEdit: state.canEdit(event),
                            canRemove: state.canRemove(event),
                            onEdit: { newText in state.editText(event.id, to: newText) },
                            onRemove: { remove(event) }
                        )
                    }
                }

                if let observation = state.observation {
                    noticedCard(observation)
                }

                if let earlierPoint = state.earlierPoint {
                    earlierPointCard(earlierPoint)
                }

                Text(ReplayCopy.disclaimer)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.s5)
            .padding(.top, Space.s6)
            .padding(.bottom, Space.s8)
            .pageEntrance(appeared)
        }
    }

    private func remove(_ event: CravingReplayEvent) {
        if event.source == .claudeInterpretation {
            state.markInaccurate(event.id)
        } else {
            state.remove(event.id)
        }
    }

    // MARK: "What Puffley noticed" (contract §8)

    private func noticedCard(_ observation: String) -> some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(ReplayCopy.noticedHeader)
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(observation)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Earlier point + prepare handoff (contract §7/§8)

    private func earlierPointCard(_ point: ReplayEarlierPoint) -> some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text(point.label)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(point.reason)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                // Never a dead end: after tapping, the confirmation replaces the
                // button so "prepare earlier" always gives visible feedback,
                // mirroring `ClosedView`'s "Prepare for tomorrow?" handoff.
                if state.prepareOutcome != nil {
                    Text(state.prepareConfirmationText())
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else {
                    PrimaryButton(ReplayCopy.earlierPointAction) {
                        PuffleyHaptic.selection.perform()
                        state.prepareEarlier()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.easeInOut(duration: 0.25), value: state.prepareOutcome)
    }
}

/// Crisis suppression (contract §9, P-R8). `CrisisResourceView` is bound to
/// `CravingState` (frozen, out of scope here), so Replay carries its own
/// screen — identical resources and treatment, driven by `ReplayState`.
private struct ReplayCrisisResourceView: View {
    let state: ReplayState

    private let resources = CrisisResources.current()
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s6) {
                Spacer(minLength: Space.s7)

                VStack(spacing: Space.s3) {
                    Text("You deserve support right now.")
                        .font(Typo.title1)
                        .foregroundStyle(Palette.inkPrimary)
                        .multilineTextAlignment(.center)
                    Text("If this feels bigger than a craving, please reach out — these people are here to help, any time.")
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Space.s5)

                VStack(spacing: Space.s3) {
                    ForEach(resources) { resource in
                        resourceRow(resource)
                    }
                }
                .padding(.horizontal, Space.s5)

                Spacer(minLength: Space.s4)

                TertiaryButton("Back") {
                    PuffleyHaptic.selection.perform()
                    state.dismissCrisisResources()
                }
                .padding(.horizontal, Space.s5)
                .padding(.bottom, Space.s6)
            }
            .pageEntrance(appeared)
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder private func resourceRow(_ r: CrisisResource) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(r.name).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
            Text(r.detail).font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(action(r))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func action(_ r: CrisisResource) -> some View {
        if let tel = r.telNumber, let url = URL(string: "tel://\(tel)") {
            Link(destination: url) { Color.clear }.accessibilityLabel("Call \(r.name)")
        } else if let sms = r.smsNumber, let url = URL(string: "sms:\(sms)&body=\(r.smsBody ?? "")") {
            Link(destination: url) { Color.clear }.accessibilityLabel("Text \(r.name)")
        }
    }
}

#if DEBUG
#Preview("Replay — rich (Claude-augmented), 320pt") {
    ReplayView(state: .preview(ReplayPreviewFixtures.rich))
        .frame(width: 320)
}

#Preview("Replay — rich (Claude-augmented), 440pt") {
    ReplayView(state: .preview(ReplayPreviewFixtures.rich))
        .frame(width: 440)
}

#Preview("Replay — sparse / insufficient") {
    ReplayView(state: .preview(ReplayPreviewFixtures.sparse))
}

#Preview("Replay — lapse (\"I vaped\")") {
    ReplayView(state: .preview(ReplayPreviewFixtures.lapse))
}

#Preview("Replay — XXL Dynamic Type") {
    ReplayView(state: .preview(ReplayPreviewFixtures.rich))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
#endif
