import SwiftUI

/// The Settings screen (`docs/ui-spec.md` §8.8, `docs/ui-spec-v2.md`). Groups:
/// **Your plan** (Log a session, Starting number) and **Your data** (Export).
/// Adjust-baseline and session presentation are wired by the orchestrator; the
/// domain/persistence lives behind the injected closures/state.
///
/// Owns its own `NavigationStack` so the "Settings" title renders correctly
/// regardless of how the orchestrator embeds it in the tab bar.
public struct SettingsView: View {
    private let makeExport: () -> ExportService?
    private let currentPlan: TaperPlan?
    private let onAdjustBaseline: (Int) -> Void
    private let makeSession: () -> SessionState?
    /// Orchestrator-injected recovery mode picker (Factual/Encouraging/Minimal).
    /// Optional and additive: `nil` leaves Settings exactly as it was.
    private let recoveryModePicker: AnyView?
    /// Orchestrator-injected Real-World Agent controls (opt-in + saved Work region).
    /// Optional/additive: `nil` hides the section entirely.
    private let agentSection: AnyView?
    /// Lets the person choose which "Other options" appear during a craving.
    /// Optional/additive: `nil` hides the section entirely.
    @State private var cravingOptions: CravingOptionsState?
    /// Where clinical questions Puffley declined to answer are read back.
    /// Optional/additive: `nil` hides the row entirely.
    private let savedQuestions: ClinicalQuestionStore?

    /// Builds the consultation session with the app's real stores attached.
    ///
    /// A closure rather than the stores themselves: Settings has no business knowing what
    /// persistence the clinic flow needs, and passing them individually would mean editing
    /// this signature again the next time approval has to write somewhere. `nil` falls
    /// back to a session with the real voice and no stores, which is the previews' case.
    ///
    /// This exists because its absence was a real defect. Approving a plan wrote only the
    /// plan document, so the Passport said "Dr Chen agreed — 5 a day" while Today went on
    /// computing puffs from the onboarding baseline. The consultation changed what the app
    /// *said* and nothing about what it *did*.
    private let makeClinicSession: (() -> ClinicSessionState)?

    /// `SessionState` is a reference type without `Identifiable`; this wrapper
    /// gives `.fullScreenCover(item:)` the identity it needs without editing it.
    private struct SessionPresentation: Identifiable { let id = UUID(); let state: SessionState }

    @State private var appeared = false
    @State private var showingAdjustBaseline = false
    @State private var showingAddActivity = false
    @State private var session: SessionPresentation?
    @State private var showingSavedQuestions = false
    /// Held rather than constructed inside the presentation closure: that closure is
    /// re-evaluated on every redraw, so building the session there would hand the
    /// recording screen a brand-new state object mid-consultation. Presenting by
    /// `item:` also gives each consultation a clean session rather than reusing the
    /// last one's.
    @State private var clinicSession: ClinicSessionState?
    /// The clinician's Continuity Plan — where an imported plan is read back, and the
    /// only route to importing one by paste (the scan path is the QR handover).
    @State private var showingContinuityPlan = false

    public init(makeExport: @escaping () -> ExportService?,
                currentPlan: TaperPlan? = nil,
                onAdjustBaseline: @escaping (Int) -> Void = { _ in },
                makeSession: @escaping () -> SessionState? = { nil },
                recoveryModePicker: AnyView? = nil,
                agentSection: AnyView? = nil,
                cravingOptions: CravingOptionsState? = nil,
                savedQuestions: ClinicalQuestionStore? = nil,
                makeClinicSession: (() -> ClinicSessionState)? = nil) {
        self.makeExport = makeExport
        self.currentPlan = currentPlan
        self.onAdjustBaseline = onAdjustBaseline
        self.makeSession = makeSession
        self.recoveryModePicker = recoveryModePicker
        self.agentSection = agentSection
        _cravingOptions = State(initialValue: cravingOptions)
        self.savedQuestions = savedQuestions
        self.makeClinicSession = makeClinicSession
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s6) {
                        if currentPlan != nil {
                            VStack(alignment: .leading, spacing: Space.s3) {
                                sectionLabel("Your plan")
                                VStack(spacing: 0) {
                                    settingsRow("Log a session", systemImage: "timer") {
                                        if let s = makeSession() { session = SessionPresentation(state: s) }
                                    }
                                    Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                                    settingsRow("Starting number", systemImage: "slider.horizontal.3") {
                                        showingAdjustBaseline = true
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .fill(Palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .strokeBorder(Palette.hairline, lineWidth: 1)
                                )
                            }
                        }

                        if savedQuestions != nil {
                            VStack(alignment: .leading, spacing: Space.s3) {
                                sectionLabel("For your next appointment")
                                VStack(spacing: 0) {
                                    settingsRow("Questions to ask someone",
                                                systemImage: "bookmark") {
                                        showingSavedQuestions = true
                                    }
                                    Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                                    // Always offered, plan or no plan: with one it is
                                    // where the person re-reads what their clinician
                                    // asked for, and without one it is the only way to
                                    // enter a plan by hand when a camera can't scan it.
                                    settingsRow("Your clinician's plan",
                                                systemImage: "doc.text") {
                                        showingContinuityPlan = true
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .fill(Palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .strokeBorder(Palette.hairline, lineWidth: 1)
                                )
                            }
                        }

                        // Clinician-facing, and labelled as such. This is the one
                        // surface in the app not addressed to the person using it, so
                        // it gets its own section and its own explanation rather than
                        // sitting among the patient's own settings looking like one.
                        VStack(alignment: .leading, spacing: Space.s3) {
                            sectionLabel("For clinicians")
                            VStack(spacing: 0) {
                                settingsRow("Record a consultation",
                                            systemImage: "waveform") {
                                    // The real voice AND the real stores, only here:
                                    // previews and tests keep the silent, store-less
                                    // default. Without the stores, approving a plan
                                    // wrote a document and changed no behaviour.
                                    clinicSession = makeClinicSession?()
                                        ?? ClinicSessionState(speaker: HTTPConsultationSpeaker())
                                }
                            }
                            .background(
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                    .fill(Palette.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                    .strokeBorder(Palette.hairline, lineWidth: 1)
                            )
                            Text("For your clinician to use with you in an appointment. Puffley drafts a plan from what you both agree, and you'll both check it before anything is issued.")
                                .font(Typo.caption)
                                .foregroundStyle(Palette.inkTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let recoveryModePicker {
                            VStack(alignment: .leading, spacing: Space.s3) {
                                sectionLabel("Your rhythm")
                                recoveryModePicker
                            }
                        }

                        if let agentSection {
                            agentSection
                        }

                        if let cravingOptions {
                            VStack(alignment: .leading, spacing: Space.s3) {
                                sectionLabel("During a craving")
                                VStack(spacing: 0) {
                                    ForEach(Array(cravingOptions.actions.enumerated()), id: \.element.id) { index, action in
                                        optionToggleRow(action, options: cravingOptions)
                                        if index < cravingOptions.actions.count - 1 || cravingOptions.canAddMore {
                                            Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                                        }
                                    }
                                    if cravingOptions.canAddMore {
                                        Button {
                                            PuffleyHaptic.selection.perform()
                                            showingAddActivity = true
                                        } label: {
                                            HStack(spacing: Space.s3) {
                                                Image(systemName: "plus.circle.fill")
                                                    .font(.system(size: 20, weight: .medium))
                                                    .foregroundStyle(Palette.primary)
                                                    .frame(width: 28)
                                                Text("Add your own")
                                                    .font(Typo.headline)
                                                    .foregroundStyle(Palette.primary)
                                                Spacer(minLength: Space.s2)
                                            }
                                            .padding(Space.s5)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .pressable()
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .fill(Palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .strokeBorder(Palette.hairline, lineWidth: 1)
                                )
                                Text("Choose what Puffley offers under \u{201C}Other options\u{201D} during a craving. Waiting and holding are always there.")
                                    .font(Typo.footnote)
                                    .foregroundStyle(Palette.inkTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.leading, Space.s1)
                            }
                        }

                        VStack(alignment: .leading, spacing: Space.s3) {
                            sectionLabel("Your data")
                            ExportSection(makeExport: makeExport)
                        }

                        // Last, deliberately: someone reaches it having seen what the app
                        // does, which is when a statement of what it does *not* do means
                        // something. Not a legal footer — see the type's own note.
                        VStack(alignment: .leading, spacing: Space.s3) {
                            sectionLabel("What this is")
                            WhatPuffleyIsNotCard()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.s5)
                    .padding(.top, Space.s6)
                    .padding(.bottom, Space.s6)
                    .pageEntrance(appeared)
                }
            }
            .navigationTitle("Settings")
            .onAppear { appeared = true }
            .sheet(isPresented: $showingSavedQuestions) {
                if let savedQuestions {
                    SavedQuestionsView(store: savedQuestions) { showingSavedQuestions = false }
                }
            }
            // `ImportPlanView` brings its own canvas and its own "Done", so it is
            // presented bare rather than wrapped in another NavigationStack.
            .sheet(isPresented: $showingContinuityPlan) {
                ImportPlanView { showingContinuityPlan = false }
            }
            // Full-screen: a consultation is the whole of the clinician's attention
            // for its duration, and a sheet that can be swiped away mid-recording is
            // a recording that gets lost.
            .fullScreenCover(item: $clinicSession) { session in
                ClinicFlowView(state: session) { clinicSession = nil }
            }
            .sheet(isPresented: $showingAdjustBaseline) {
                if let currentPlan {
                    AdjustBaselineView(currentPlan: currentPlan) { newBaseline in
                        onAdjustBaseline(newBaseline)
                        showingAdjustBaseline = false
                    }
                }
            }
            .sheet(isPresented: $showingAddActivity) {
                if let cravingOptions {
                    AddActivityForm { label, systemImage in
                        cravingOptions.addCustom(label: label, systemImage: systemImage)
                        showingAddActivity = false
                    } onCancel: {
                        showingAddActivity = false
                    }
                }
            }
            .fullScreenCover(item: $session) { p in
                SessionView(state: p.state)
                    .overlay(alignment: .topTrailing) {
                        Button("Done") { session = nil }
                            .font(Typo.subhead)
                            .foregroundStyle(Palette.primary)
                            .padding(Space.s5)
                    }
            }
        }
    }

    private func settingsRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s3) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.primary)
                    .frame(width: 28)
                Text(title)
                    .font(Typo.headline)
                    .foregroundStyle(Palette.inkPrimary)
                Spacer(minLength: Space.s2)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.inkTertiary)
            }
            .padding(Space.s5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressable()
    }

    private func optionToggleRow(_ action: TinyAction, options: CravingOptionsState) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: action.systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.primary)
                .frame(width: 28)
            Text(action.label)
                .font(Typo.headline)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s2)
            if action.isCustom {
                Button {
                    PuffleyHaptic.selection.perform()
                    options.removeCustom(action)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Palette.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(action.label)")
            }
            Toggle("", isOn: Binding(
                get: { options.isEnabled(action) },
                set: { options.setEnabled(action, $0) }
            ))
            .labelsHidden()
            .tint(Palette.primary)
            // Named here rather than on the row. Combining the row into one
            // element stripped the switch trait (so swipe-to-adjust did
            // nothing) and overwrote the Remove button's own label, leaving the
            // only way to delete a custom activity unreachable.
            .accessibilityLabel(action.label)
        }
        .padding(Space.s5)
        .contentShape(Rectangle())
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(Typo.subhead)
            .foregroundStyle(Palette.inkTertiary)
            .padding(.leading, Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Settings — default") {
    SettingsView(makeExport: { nil },
                 currentPlan: TaperPlan(anchorValue: 60, anchorDate: Date(), weeklyReductionRate: 0.1, floorTarget: 1),
                 cravingOptions: .preview())
}
