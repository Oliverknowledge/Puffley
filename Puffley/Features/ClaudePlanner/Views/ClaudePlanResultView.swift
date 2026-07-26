import SwiftUI

/// The hero result of the planner (claude-planner-api-contract §9). One screen,
/// no chat transcript, three sections:
///
/// 1. **What Puffley noticed** — the pattern summary.
/// 2. **Your preparation plan** — offset, delay preset, replacement action,
///    optional environmental action and coping statement, all editable inline
///    and constrained to what the packet allows.
/// 3. **Why this was suggested** — the deterministic evidence and every cited
///    `EvidenceReference`, with the "observation, not proof" line rendered beside
///    any preparedness figures.
///
/// On `.fallback` it shows the calm deterministic message and a Start-a-delay
/// button instead. Every number shown comes from the packet / response — nothing
/// is invented, and no causal / predictive / medical claim is made.
public struct ClaudePlanResultView: View {
    @Bindable private var state: ClaudePlannerState
    private let onPrepareReminder: () -> Void
    private let onStartDelay: () -> Void
    private let onDismiss: () -> Void

    @State private var showingEvidence = false
    /// Progressive disclosure (contract §4.2): the plan reads as a calm sentence at
    /// rest; the existing chips/menus stay one tap away behind "Adjust".
    @State private var isAdjusting = false
    /// "Why this was suggested" is collapsed by default — evidence on demand.
    @State private var isWhyExpanded = false

    /// The frozen honesty line shown near any preparedness figures (contract §9).
    private static let observationLine =
        "This is an observation, not proof that preparation caused the difference."

    /// - Parameters:
    ///   - onPrepareReminder: routes to the existing consented pre-arm.
    ///   - onStartDelay: starts a manual delay now.
    ///   - onDismiss: dismisses without saving.
    public init(state: ClaudePlannerState,
                onPrepareReminder: @escaping () -> Void,
                onStartDelay: @escaping () -> Void,
                onDismiss: @escaping () -> Void) {
        self._state = Bindable(state)
        self.onPrepareReminder = onPrepareReminder
        self.onStartDelay = onStartDelay
        self.onDismiss = onDismiss
    }

    public var body: some View {
        NavigationStack {
            Group {
                if state.phase == .fallback {
                    fallbackContent
                } else {
                    resultContent
                }
            }
            .background(Palette.canvas)
            .navigationTitle("Prepare with Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        state.dismiss()
                        onDismiss()
                    }
                    .foregroundStyle(Palette.primary)
                }
            }
            .sheet(isPresented: $showingEvidence) {
                EvidenceSheet(evidence: state.insightEvidence)
            }
        }
    }

    // MARK: Result

    private var resultContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s6) {
                if state.isFixture { exampleMarker }
                noticedSection        // 1. Insight leads, quiet.
                planProseSection      // 2. The plan as a sentence; "Adjust" reveals the controls.
                whyDisclosureSection  // 4. Why, collapsed by default.
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.s5)
            .padding(.top, Space.s5)
            .padding(.bottom, Space.s7)
        }
        .safeAreaInset(edge: .bottom) { resultActions }
    }

    /// A small, unobtrusive "example" marker for demo mode (contract §11).
    private var exampleMarker: some View {
        Text("Example")
            .font(Typo.caption)
            .foregroundStyle(Palette.inkTertiary)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, Space.s1)
            .background(
                Capsule().fill(Palette.surfaceSunken)
            )
            .accessibilityLabel("Example plan")
    }

    // MARK: Section 1 — What Puffley noticed

    private var noticedSection: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                sectionHeader("What Puffley noticed", systemImage: "eye")
                if let summary = state.response?.patternSummary, !summary.isEmpty {
                    Text(summary)
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Section 2 — Your preparation plan (prose first, controls on demand)

    /// The plan as a calm sentence, composed ENTIRELY from the already-selected
    /// state values (offset, delay, first move, optional environmental action, and
    /// the person's own coping words). No new claim or content — the same editable
    /// model, read back as prose so the screen leads with meaning, not controls.
    private var planSentence: String {
        var clauses = ["Start \(state.editedOffsetMinutes) min before",
                       "pause \(state.editedDelayMinutes) min"]
        if let move = replacementLabelForSentence { clauses.append(move) }
        if let env = environmentalLabelForSentence { clauses.append(env) }
        var sentence = clauses.joined(separator: ", ")
        let coping = state.editedCopingStatement.trimmingCharacters(in: .whitespacesAndNewlines)
        if !coping.isEmpty {
            sentence += ", and tell yourself: \u{201C}\(coping)\u{201D}"
        }
        return sentence + "."
    }

    /// The selected first-move label, lowercased at the start so it reads inside the
    /// sentence. Returns nil when nothing is selected (never fabricates a move).
    private var replacementLabelForSentence: String? {
        guard let label = state.replacementOptions.first(where: { $0.id == state.editedReplacementActionID })?.label,
              !label.isEmpty else { return nil }
        return lowercasedFirst(label)
    }

    private var environmentalLabelForSentence: String? {
        guard let id = state.editedEnvironmentalActionID,
              let label = state.environmentalOptions.first(where: { $0.id == id })?.label,
              !label.isEmpty else { return nil }
        return lowercasedFirst(label)
    }

    private func lowercasedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.lowercased() + s.dropFirst()
    }

    private var planProseSection: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                sectionHeader("Your preparation plan", systemImage: "slider.horizontal.3")

                Text(planSentence)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Your plan: \(planSentence)")

                disclosureToggle(title: isAdjusting ? "Done adjusting" : "Adjust",
                                 isExpanded: isAdjusting,
                                 tint: Palette.primary) {
                    isAdjusting.toggle()
                }

                if isAdjusting {
                    planControls
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.2), value: isAdjusting)
        }
    }

    /// The existing chips/menus — logic unchanged, simply revealed under "Adjust".
    private var planControls: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
                editGroup("Start preparing") {
                    chipRow(Self.offsetLabels(state), isSelected: { $0.value == state.editedOffsetMinutes }) {
                        state.setOffsetMinutes($0.value)
                    }
                }

                editGroup("Delay length") {
                    chipRow(delayLabels, isSelected: { $0.value == state.editedDelayMinutes }) {
                        state.setDelayMinutes($0.value)
                    }
                }

                editGroup("First move") {
                    actionMenu(options: state.replacementOptions,
                               selectedID: state.editedReplacementActionID) {
                        state.setReplacementActionID($0)
                    }
                }

                if !state.environmentalOptions.isEmpty {
                    editGroup("And, if it helps") {
                        environmentalMenu
                    }
                }

                editGroup("Say to yourself") {
                    TextField("A calm reminder in your words", text: $state.editedCopingStatement, axis: .vertical)
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkPrimary)
                        .lineLimit(1...4)
                        .padding(Space.s3)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(Palette.surfaceSunken)
                        )
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Section 3 — Why this was suggested (collapsed by default)

    private var whyDisclosureSection: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Button {
                    PuffleyHaptic.selection.perform()
                    isWhyExpanded.toggle()
                } label: {
                    HStack(spacing: Space.s2) {
                        sectionHeader("Why this was suggested", systemImage: "list.bullet.rectangle")
                        Spacer(minLength: Space.s2)
                        Image(systemName: "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.inkTertiary)
                            .rotationEffect(.degrees(isWhyExpanded ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Why this was suggested")
                .accessibilityHint(isWhyExpanded ? "Hides the explanation" : "Shows the explanation")

                if isWhyExpanded {
                    whyDetails
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.2), value: isWhyExpanded)
        }
    }

    private var whyDetails: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ForEach(Array((state.response?.evidenceReferences ?? []).enumerated()), id: \.offset) { _, ref in
                bullet(ref.claim)
            }

            if let facts = state.preparednessComparison {
                comparisonBlock(facts)
            }

            if let limitations = state.response?.limitations, !limitations.isEmpty {
                Divider().overlay(Palette.hairline).padding(.vertical, Space.s1)
                ForEach(Array(limitations.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            TertiaryButton("View evidence") { showingEvidence = true }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func comparisonBlock(_ facts: PreparednessFacts) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s4) {
                comparisonStat("Prepared", resisted: facts.preparedResisted, total: facts.preparedTotal)
                comparisonStat("Not prepared", resisted: facts.unpreparedResisted, total: facts.unpreparedTotal)
            }
            Text(Self.observationLine)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                .fill(Palette.surfaceSunken)
        )
    }

    private func comparisonStat(_ label: String, resisted: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
            Text("\(resisted) of \(total)")
                .font(Typo.headline)
                .monospacedDigit()
                .foregroundStyle(Palette.inkPrimary)
            Text("waited it out")
                .font(Typo.caption)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(resisted) of \(total) waited it out")
    }

    // MARK: Result actions

    private var resultActions: some View {
        VStack(spacing: Space.s3) {
            if state.isSaved {
                Label("Plan saved", systemImage: "checkmark.circle.fill")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.primary)
            }
            PrimaryButton(state.isSaved ? "Save changes" : "Save plan") {
                PuffleyHaptic.commit.perform()
                state.savePlan()
            }
            HStack(spacing: Space.s3) {
                SecondaryButton("Prepare reminder") {
                    PuffleyHaptic.commit.perform()
                    onPrepareReminder()
                }
                SecondaryButton("Start a delay now") {
                    PuffleyHaptic.commit.perform()
                    onStartDelay()
                }
            }
            if state.canRegenerate {
                TertiaryButton("Regenerate") { state.regenerate() }
            }
        }
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s3)
        .padding(.bottom, Space.s4)
        .background(.ultraThinMaterial)
    }

    // MARK: Fallback

    private var fallbackContent: some View {
        VStack(spacing: Space.s5) {
            Spacer(minLength: Space.s6)
            Image(systemName: "cloud")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
            Text(ClaudePlannerState.fallbackMessage)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.s5)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Space.s3) {
                PrimaryButton("Start a delay now") {
                    PuffleyHaptic.commit.perform()
                    onStartDelay()
                }
                if state.canRegenerate {
                    TertiaryButton("Try again") { state.regenerate() }
                }
            }
            .padding(.horizontal, Space.s5)
            .padding(.top, Space.s3)
            .padding(.bottom, Space.s4)
            .background(.ultraThinMaterial)
        }
    }

    // MARK: Building blocks

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.primary)
        }
    }

    /// A compact inline disclosure control (the "Adjust" affordance) — a tinted
    /// label with a chevron that rotates when its section is open.
    private func disclosureToggle(title: String,
                                  isExpanded: Bool,
                                  tint: Color,
                                  action: @escaping () -> Void) -> some View {
        Button {
            PuffleyHaptic.selection.perform()
            action()
        } label: {
            HStack(spacing: Space.s2) {
                Text(title)
                    .font(Typo.buttonLabel)
                    .foregroundStyle(tint)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func editGroup<Content: View>(_ title: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(title)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Image(systemName: "circle.fill")
                .font(.system(size: 5))
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.callout)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Chips (horizontal scroll — never overflows)

    private struct ChipLabel: Equatable { let text: String; let value: Int }

    private var delayLabels: [ChipLabel] {
        state.delayDurationOptions.map { ChipLabel(text: "\($0.minutes) min", value: $0.minutes) }
    }

    private static func offsetLabels(_ state: ClaudePlannerState) -> [ChipLabel] {
        ClaudePlannerState.offsetOptions.map { ChipLabel(text: "\($0) min before", value: $0) }
    }

    private func chipRow(_ labels: [ChipLabel],
                         isSelected: @escaping (ChipLabel) -> Bool,
                         onTap: @escaping (ChipLabel) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s2) {
                ForEach(labels, id: \.value) { label in
                    let selected = isSelected(label)
                    Button {
                        PuffleyHaptic.selection.perform()
                        onTap(label)
                    } label: {
                        Text(label.text)
                            .font(Typo.subhead)
                            .foregroundStyle(selected ? Palette.inkOnColor : Palette.primary)
                            .padding(.horizontal, Space.s3)
                            .padding(.vertical, Space.s2)
                            .background(
                                Capsule().fill(selected ? Palette.primary : Palette.primaryTint)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .padding(.vertical, Space.s1)
        }
    }

    // MARK: Action menus (compact, accessible, no overflow)

    private func actionMenu(options: [AllowedAction],
                            selectedID: String,
                            onSelect: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.id) { action in
                Button {
                    PuffleyHaptic.selection.perform()
                    onSelect(action.id)
                } label: {
                    if action.id == selectedID {
                        Label(action.label, systemImage: "checkmark")
                    } else {
                        Text(action.label)
                    }
                }
            }
        } label: {
            menuLabel(options.first { $0.id == selectedID }?.label ?? "Choose")
        }
    }

    private var environmentalMenu: some View {
        Menu {
            Button {
                PuffleyHaptic.selection.perform()
                state.setEnvironmentalActionID(nil)
            } label: {
                if state.editedEnvironmentalActionID == nil {
                    Label("None", systemImage: "checkmark")
                } else {
                    Text("None")
                }
            }
            ForEach(state.environmentalOptions, id: \.id) { action in
                Button {
                    PuffleyHaptic.selection.perform()
                    state.setEnvironmentalActionID(action.id)
                } label: {
                    if action.id == state.editedEnvironmentalActionID {
                        Label(action.label, systemImage: "checkmark")
                    } else {
                        Text(action.label)
                    }
                }
            }
        } label: {
            let current = state.environmentalOptions.first { $0.id == state.editedEnvironmentalActionID }
            menuLabel(current?.label ?? "None")
        }
    }

    private func menuLabel(_ text: String) -> some View {
        HStack(spacing: Space.s2) {
            Text(text)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s2)
            Image(systemName: "chevron.up.chevron.down")
                .font(.footnote)
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Palette.surfaceSunken)
        )
    }
}

#if DEBUG
#Preview("Result — established") {
    Color.clear.sheet(isPresented: .constant(true)) {
        ClaudePlanResultView(state: .preview(.resultEstablished),
                             onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Result — with comparison") {
    Color.clear.sheet(isPresented: .constant(true)) {
        ClaudePlanResultView(state: .preview(.resultWithComparison),
                             onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Result — saved") {
    Color.clear.sheet(isPresented: .constant(true)) {
        ClaudePlanResultView(state: .preview(.saved),
                             onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Result — fixture marked") {
    Color.clear.sheet(isPresented: .constant(true)) {
        ClaudePlanResultView(state: .preview(.fixtureMarked),
                             onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Result — fallback") {
    Color.clear.sheet(isPresented: .constant(true)) {
        ClaudePlanResultView(state: .preview(.fallback),
                             onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Result — XXL") {
    ClaudePlanResultView(state: .preview(.resultWithComparison),
                         onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
        .dynamicTypeSize(.accessibility2)
}
#endif
