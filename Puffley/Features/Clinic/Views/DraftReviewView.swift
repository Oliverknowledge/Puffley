import SwiftUI

/// The draft plan, for the clinician to check.
///
/// **This is a document being read, not a form being filled.** It opens with a
/// sentence about what Puffley heard, then the plan itself as headed sections of
/// prose. Every line is editable in place and every extracted line can show the
/// exchange it came from, but neither is demanded: a clinician who agrees with all of
/// it scrolls once and approves.
///
/// **What was dropped is shown as prominently as what was kept.** The block at the top
/// naming items whose evidence did not hold is the honest half of the claim — a
/// feature that silently discarded them would be one whose failures are invisible,
/// which is the property this whole design exists to avoid.
struct DraftReviewView: View {
    @Bindable var state: ClinicSessionState
    var onCancel: () -> Void = {}

    @State private var appeared = false
    @State private var showingTranscript = false
    @State private var showingAddMenu = false

    private var draft: ConsultationDraft? { state.draft }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    if let draft { attributionBlock(draft) }
                    if !state.droppedItems.isEmpty { droppedBlock }
                    if let draft, !draft.uncertainties.isEmpty { uncertaintyBlock(draft) }
                    sections
                    taperSection
                    reviewDateSection
                    summarySection
                    clinicianSection
                    transcriptLink
                    Spacer(minLength: Space.s8)
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .pageEntrance(appeared)
            }
            .safeAreaInset(edge: .bottom) {
                BottomCTABar(primaryTitle: Copy.showPatient, isEnabled: canContinue) {
                    PuffleyHaptic.commit.perform()
                    state.presentToPatient()
                } secondary: {
                    TertiaryButton(Copy.discard) {
                        PuffleyHaptic.selection.perform()
                        onCancel()
                    }
                }
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showingTranscript) {
            if let transcript = state.transcript {
                TranscriptSheet(transcript: transcript)
            }
        }
    }

    // MARK: - Header

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.title)
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// States plainly what came from where. The counts are the engine's, not a claim:
    /// they are the number of items on screen.
    private var subtitle: String {
        guard let draft, !draft.transcript.turns.isEmpty else { return Copy.subtitleBlank }
        let edited = draft.editedItemCount
        let base = Copy.subtitleExtracted(draft.includedItemCount,
                                          minutes: Int(draft.transcript.durationSeconds / 60))
        return edited > 0 ? "\(base) \(Copy.subtitleEdited(edited))" : base
    }

    /// Items whose evidence did not survive re-checking on this device.
    // MARK: - Attribution

    /// Who Puffley could tell apart, stated before the plan rather than after it.
    ///
    /// **Always present, in both states.** A banner that appeared only on failure
    /// would make "two speakers identified" an unstated assumption, and the whole
    /// point of this feature is that provenance is never assumed. When attribution
    /// held, this is one quiet confirming line; when it did not, it is the block that
    /// explains why and holds the approval until a human vouches for it.
    @ViewBuilder private func attributionBlock(_ draft: ConsultationDraft) -> some View {
        if draft.transcript.requiresAttributionVerification {
            VStack(alignment: .leading, spacing: Space.s3) {
                HStack(spacing: Space.s2) {
                    Image(systemName: "person.2.slash")
                        .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                        .foregroundStyle(Palette.accentInk)
                        .accessibilityHidden(true)
                    Text(Copy.attributionTitle(draft.transcript.attribution))
                        .font(Typo.bodyEmphasis)
                        .foregroundStyle(Palette.inkPrimary)
                }
                Text(Copy.attributionBody(draft.transcript.attribution))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                // The confirmation itself. A toggle rather than a button because it is
                // a state the clinician can withdraw as easily as give — an attestation
                // you cannot take back is one people stop reading before making.
                Toggle(isOn: Binding(
                    get: { draft.attributionConfirmed },
                    set: { confirmed in state.update { $0.attributionConfirmed = confirmed } }
                )) {
                    Text(Copy.attributionConfirm)
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .tint(Palette.primary)
            }
            .padding(Space.s5)
            .background(Palette.accentTint, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .accessibilityElement(children: .contain)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Image(systemName: "checkmark.circle.fill")
                    .font(Typo.footnote.weight(.semibold))
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
                Text(Copy.attributionIdentified)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Copy.attributionIdentified)

                // Which voice is the clinician is a guess (whoever spoke first), so the
                // line stating it carries its own correction. Sitting anywhere else
                // would separate the claim from the way to fix it.
                if draft.canSwapSpeakers {
                    Spacer(minLength: Space.s2)
                    Button(Copy.swapSpeakers) {
                        PuffleyHaptic.selection.perform()
                        state.swapSpeakers()
                    }
                    .font(Typo.footnote.weight(.semibold))
                    .foregroundStyle(Palette.primary)
                    .accessibilityHint(Copy.swapSpeakersHint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder private var droppedBlock: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                    .foregroundStyle(Palette.accentInk)
                    .accessibilityHidden(true)
                Text(Copy.droppedTitle(state.droppedItems.count))
                    .font(Typo.bodyEmphasis)
                    .foregroundStyle(Palette.inkPrimary)
            }
            Text(Copy.droppedIntro)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(state.droppedItems) { dropped in
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("“\(dropped.text)”")
                        .font(Typo.footnote)
                        .italic()
                        .foregroundStyle(Palette.inkSecondary)
                    Text(dropped.reason.explanation)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s5)
        .background(Palette.accentTint, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// What the extraction said it was unsure about. Reported, never resolved by
    /// guessing — so it is on the screen rather than in a log.
    @ViewBuilder private func uncertaintyBlock(_ draft: ConsultationDraft) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                ProvenanceGlyph(.claudeReading)
                Text(Copy.uncertainTitle)
                    .font(Typo.subhead)
                    .foregroundStyle(ProvenanceLevel.claudeReading.tagColor)
            }
            ForEach(draft.uncertainties, id: \.self) { note in
                Text("• \(note)")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .provenanceContainer(.claudeReading)
    }

    // MARK: - The plan

    @ViewBuilder private var sections: some View {
        if let draft {
            VStack(alignment: .leading, spacing: Space.s6) {
                section(Copy.goalHeading) {
                    DraftItemRow(item: goalBinding, transcript: draft.transcript, label: nil)
                }

                section(Copy.triggersHeading, count: draft.triggers.count, max: 4,
                        onAdd: { addTrigger() }) {
                    ForEach(draft.triggers.indices, id: \.self) { index in
                        DraftItemRow(item: triggerBinding(index), transcript: draft.transcript)
                    }
                }

                section(Copy.interventionsHeading, count: draft.interventions.count, max: 4,
                        onAdd: { addIntervention() }) {
                    ForEach(draft.interventions.indices, id: \.self) { index in
                        DraftItemRow(
                            item: interventionItemBinding(index),
                            transcript: draft.transcript,
                            accessory: AnyView(kindPicker(index))
                        )
                    }
                }

                section(Copy.prohibitionsHeading) {
                    ForEach(draft.prohibitions.indices, id: \.self) { index in
                        prohibitionRow(index)
                    }
                    medicationAlways
                }

                section(Copy.escalationsHeading, count: draft.escalations.count, max: 3,
                        onAdd: { addEscalation() }) {
                    ForEach(draft.escalations.indices, id: \.self) { index in
                        DraftItemRow(
                            item: escalationItemBinding(index),
                            transcript: draft.transcript,
                            accessory: AnyView(actionPicker(index)),
                            characterLimit: 120
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder private func section<Content: View>(_ heading: String,
                                                     count: Int = 0, max: Int = 0,
                                                     onAdd: (() -> Void)? = nil,
                                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack {
                Text(heading)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                Spacer()
                // The schema's cap, enforced by hiding the control rather than by
                // showing an error after the fact.
                if let onAdd, count < max {
                    Button {
                        PuffleyHaptic.selection.perform()
                        onAdd()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                            Text(Copy.add)
                        }
                        .font(Typo.caption.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                    }
                    .accessibilityLabel("\(Copy.add) \(heading)")
                }
            }
            content()
        }
    }

    /// The medication boundary, stated as the constant it is.
    ///
    /// Shown whether or not the clinician mentioned it, and with no remove control,
    /// because `ContinuityAuthority.alwaysProhibited` enforces it in the app with or
    /// without a plan. Offering to delete something that cannot be deleted would be a
    /// lie about who is in charge of it.
    @ViewBuilder private var medicationAlways: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: "lock")
                .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(Copy.alwaysMedication)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                Text(Copy.alwaysMedicationDetail)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func prohibitionRow(_ index: Int) -> some View {
        if let draft, draft.prohibitions.indices.contains(index) {
            let prohibition = draft.prohibitions[index]
            // `medication` is rendered by `medicationAlways`; showing it twice would
            // imply the clinician's mention is what makes it hold.
            if !prohibition.isAlwaysEnforced {
                DraftItemRow(item: prohibitionItemBinding(index), transcript: draft.transcript)
            }
        }
    }

    // MARK: - Pickers

    @ViewBuilder private func kindPicker(_ index: Int) -> some View {
        if let draft, draft.interventions.indices.contains(index) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(Copy.kindLabel)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                // Wrapping rather than a fixed row: six kinds at accessibility sizes
                // will not fit on one line, and a horizontal scroller hides options.
                FlowRow(spacing: Space.s2) {
                    ForEach(ContinuityPlan.Intervention.Kind.allCases, id: \.self) { kind in
                        chip(title: Copy.kindLabel(kind),
                             isSelected: draft.interventions[index].kind == kind) {
                            state.update { $0.interventions[index].kind = kind }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func actionPicker(_ index: Int) -> some View {
        if let draft, draft.escalations.indices.contains(index) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(Copy.actionLabel)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                FlowRow(spacing: Space.s2) {
                    ForEach(ContinuityPlan.EscalationRule.Action.allCases, id: \.self) { action in
                        chip(title: Copy.actionLabel(action),
                             isSelected: draft.escalations[index].action == action) {
                            state.update { $0.escalations[index].action = action }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func chip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard !isSelected else { return }
            PuffleyHaptic.selection.perform()
            action()
        } label: {
            Text(title)
                .font(Typo.caption)
                .foregroundStyle(isSelected ? Palette.inkOnColor : Palette.inkSecondary)
                .padding(.horizontal, Space.s3)
                .padding(.vertical, Space.s2)
                .background(isSelected ? Palette.primary : Palette.surfaceSunken,
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Review date, summary, name

    /// The numbers the patient's app will actually run on.
    ///
    /// Set apart from the statement sections above because it is a different kind of
    /// thing: those record what was *said*, this is what Puffley will *do* with it. Each
    /// number shows the words that produced it, so a clinician checking this is checking
    /// a quote rather than trusting a figure.
    @ViewBuilder private var taperSection: some View {
        if let taper = draft?.taper {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text(Copy.taperHeading)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                Text(Copy.taperIntro(patient: draft?.patientFirstName ?? ""))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    taperRow(Copy.taperStarting, value: "\(taper.currentPerDay.value) a day",
                             quote: taper.currentPerDay.source)
                    if let target = taper.targetPerDay {
                        Divider().overlay(Palette.hairline)
                        taperRow(Copy.taperTarget, value: "\(target.value) a day", quote: target.source)
                    }
                    if let reaches = taper.reachesPerDay {
                        Divider().overlay(Palette.hairline)
                        taperRow(Copy.taperReaches, value: "\(reaches.value) times a day",
                                 quote: reaches.source)
                    }
                    Divider().overlay(Palette.hairline)
                    taperRow(Copy.taperRate, value: Copy.rateValue(taper.weeklyReductionPercent),
                             // The rate carries no quote by design: it is the
                             // clinician's own answer to Puffley's question, not
                             // something extracted from the consultation.
                             quote: taper.weeklyReductionPercent == nil ? nil : Copy.rateSource)
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1))
            }
        }
    }

    @ViewBuilder private func taperRow(_ label: String, value: String, quote: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                Spacer(minLength: Space.s3)
                Text(value)
                    .font(Typo.bodyEmphasis)
                    .foregroundStyle(Palette.inkPrimary)
                    .monospacedDigit()
            }
            if let quote {
                Text("“\(quote)”")
                    .font(Typo.footnote)
                    .italic()
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var reviewDateSection: some View {
        if let draft {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text(Copy.reviewHeading)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                VStack(alignment: .leading, spacing: Space.s3) {
                    DatePicker(Copy.reviewLabel,
                               selection: reviewDateBinding,
                               in: Date()...,
                               displayedComponents: .date)
                        .font(Typo.body)
                        .tint(Palette.primary)
                    Text(draft.reviewDate == nil ? Copy.reviewAbsent : Copy.reviewPresent)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if draft.reviewDate != nil {
                        Button(Copy.reviewClear) {
                            PuffleyHaptic.selection.perform()
                            state.update { $0.reviewDate = nil }
                        }
                        .font(Typo.caption)
                        .foregroundStyle(Palette.primary)
                    }
                }
                .padding(Space.s5)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1))
            }
        }
    }

    @ViewBuilder private var summarySection: some View {
        if let draft {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text(Copy.summaryHeading)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                Text(Copy.summaryIntro)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(Copy.summaryPrompt, text: summaryBinding, axis: .vertical)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .lineLimit(3...8)
                    .padding(Space.s4)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1))
                    .accessibilityLabel(Copy.summaryHeading)
                Text(Copy.remaining(320 - (draft.patientSummary?.count ?? 0)))
                    .font(Typo.caption)
                    .foregroundStyle((draft.patientSummary?.count ?? 0) > 320 ? Palette.destructive : Palette.inkTertiary)
            }
        }
    }

    @ViewBuilder private var clinicianSection: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(Copy.clinicianHeading)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            TextField(Copy.clinicianPrompt, text: $state.clinicianName)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .textInputAutocapitalization(.words)
                .padding(Space.s4)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(state.clinicianName.trimmed.isEmpty ? Palette.destructive.opacity(0.4) : Palette.hairline,
                                  lineWidth: 1))
                .accessibilityLabel(Copy.clinicianHeading)
            Text(Copy.clinicianNote)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var transcriptLink: some View {
        if let transcript = state.transcript, !transcript.turns.isEmpty {
            Button {
                PuffleyHaptic.selection.perform()
                showingTranscript = true
            } label: {
                HStack(spacing: Space.s2) {
                    Image(systemName: "text.alignleft")
                    Text(Copy.readTranscript)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .padding(Space.s4)
                .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Bindings

    /// Bindings write through `state.update`, which is the draft's single write path.
    /// Each is guarded so a binding held across a mutation cannot index out of bounds.

    private var goalBinding: Binding<ConsultationDraft.DraftItem> {
        Binding(get: { state.draft?.goal ?? .init(text: "") },
                set: { item in state.update { $0.goal = item } })
    }

    private func triggerBinding(_ index: Int) -> Binding<ConsultationDraft.DraftItem> {
        Binding(get: { state.draft?.triggers[safe: index] ?? .init(text: "") },
                set: { item in state.update { if $0.triggers.indices.contains(index) { $0.triggers[index] = item } } })
    }

    private func interventionItemBinding(_ index: Int) -> Binding<ConsultationDraft.DraftItem> {
        Binding(get: { state.draft?.interventions[safe: index]?.item ?? .init(text: "") },
                set: { item in state.update { if $0.interventions.indices.contains(index) { $0.interventions[index].item = item } } })
    }

    private func prohibitionItemBinding(_ index: Int) -> Binding<ConsultationDraft.DraftItem> {
        Binding(get: { state.draft?.prohibitions[safe: index]?.item ?? .init(text: "") },
                set: { item in state.update { if $0.prohibitions.indices.contains(index) { $0.prohibitions[index].item = item } } })
    }

    private func escalationItemBinding(_ index: Int) -> Binding<ConsultationDraft.DraftItem> {
        Binding(get: { state.draft?.escalations[safe: index]?.item ?? .init(text: "") },
                set: { item in state.update { if $0.escalations.indices.contains(index) { $0.escalations[index].item = item } } })
    }

    private var reviewDateBinding: Binding<Date> {
        Binding(get: { state.draft?.reviewDate ?? Calendar.current.date(byAdding: .day, value: 28, to: Date()) ?? Date() },
                set: { date in state.update { $0.reviewDate = date } })
    }

    private var summaryBinding: Binding<String> {
        Binding(get: { state.draft?.patientSummary ?? "" },
                set: { text in state.update { $0.patientSummary = text.isEmpty ? nil : text } })
    }

    // MARK: - Adding

    /// A clinician-authored item: no evidence, and labelled as theirs. It is not given
    /// borrowed provenance from a nearby quote — see `ConsultationDraft.Authorship`.
    private func addTrigger() {
        state.update { $0.triggers.append(.init(text: "", isClinicianAuthored: true)) }
    }

    private func addIntervention() {
        state.update { $0.interventions.append(.init(item: .init(text: "", isClinicianAuthored: true), kind: .delay)) }
    }

    private func addEscalation() {
        state.update {
            $0.escalations.append(.init(action: .bookAppointment,
                                        item: .init(text: "", isClinicianAuthored: true)))
        }
    }

    private var canContinue: Bool {
        guard let draft else { return false }
        return draft.isApprovable && !state.clinicianName.trimmed.isEmpty
    }

    enum Copy {
        static let title = "What Puffley heard"
        static let subtitleBlank = "Write the plan below. Everything here is yours — Puffley hasn't read anything into it."
        static let discard = "Discard"
        static let showPatient = "Show this to the patient"
        static let add = "Add"

        static func subtitleExtracted(_ items: Int, minutes: Int) -> String {
            let length = minutes < 1 ? "the consultation" : "\(minutes) minute\(minutes == 1 ? "" : "s") of consultation"
            return "\(items) item\(items == 1 ? "" : "s") drawn from \(length). Tap any line to change it, or tap its source to see what was said."
        }

        static func subtitleEdited(_ n: Int) -> String {
            "You've changed \(n)."
        }

        static func droppedTitle(_ n: Int) -> String {
            n == 1 ? "One item was left out" : "\(n) items were left out"
        }

        static let droppedIntro = "Puffley couldn't match these to anything in the recording, so it hasn't put them in. Add them by hand if you did say them."

        // MARK: Attribution

        /// The quiet confirming line. States what held, so the two-voice case is a
        /// stated fact rather than an unstated assumption.
        static let attributionIdentified = "Two speakers identified. Every quote below names who said it."

        /// Puffley took whoever spoke first as the clinician. Saying so plainly is what
        /// makes the correction obviously available rather than a hidden setting.
        static let swapSpeakers = "Wrong way round?"
        static let swapSpeakersHint = "Swaps the clinician and the patient on every quote."

        static func attributionTitle(_ attribution: ConsultationTranscript.Attribution) -> String {
            switch attribution {
            case .identified:   return ""
            case .unattributed: return "Only one speaker identified"
            case .partial:      return "Some speech couldn't be told apart"
            }
        }

        /// Says exactly what is and is not known, and what that costs. Never implies
        /// the words themselves are in doubt — they are quoted verbatim either way;
        /// it is only the *name* on them that is missing.
        static func attributionBody(_ attribution: ConsultationTranscript.Attribution) -> String {
            switch attribution {
            case .identified:
                return ""
            case .unattributed:
                return "Puffley heard one voice, so it can't tell which words were yours and which were the patient's. "
                    + "The quotes below are still word for word from the recording — they just don't name a speaker, "
                    + "and Puffley won't guess. Check each one is what you agreed before you approve this."
            case .partial:
                return "Puffley could separate some of the recording but not all of it. Anything it couldn't place is "
                    + "marked “Unattributed” rather than assigned to one of you. Check those before you approve this."
            }
        }

        /// The attestation. First person, and specific about what is being vouched
        /// for — a clinician signing "I confirm" needs to know what they are signing.
        static let attributionConfirm = "I've checked these quotes and they're what we agreed."

        static let uncertainTitle = "Puffley wasn't sure about"

        static let goalHeading = "The goal"
        static let triggersHeading = "When it's hardest"
        static let interventionsHeading = "What Puffley may offer"
        static let prohibitionsHeading = "What Puffley won't touch"
        static let escalationsHeading = "When to come back"

        static let kindLabel = "What kind of move is this?"
        static let actionLabel = "What should they do?"

        static let alwaysMedication = "Medicines, patches and strengths"
        static let alwaysMedicationDetail = "Always enforced, in every plan. Puffley saves medication questions for you instead of answering them."

        // MARK: The taper

        static let taperHeading = "The plan Puffley will run"
        /// Names the patient, because "they confirm it" is the whole consent story and
        /// a generic pronoun makes it sound like something the app does by itself.
        static func taperIntro(patient: String) -> String {
            let name = patient.trimmed.isEmpty ? "They" : patient.trimmed
            return "These are the numbers the app counts down from. "
                + "\(name) confirms them when setting Puffley up."
        }
        static let taperStarting = "Starting number"
        static let taperTarget = "Target"
        static let taperReaches = "Reaches for it"
        static let taperRate = "Weekly decrease"
        static let rateSource = "You chose this when Puffley asked."

        static func rateValue(_ percent: Int?) -> String {
            guard let percent else { return "Not set" }
            return "\(percent)% a week"
        }

        static let reviewHeading = "Review date"
        static let reviewLabel = "Review on"
        static let reviewPresent = "Puffley stops using this plan after that date and goes back to standing alone."
        static let reviewAbsent = "No review date set. Puffley will retire this plan automatically after six months."
        static let reviewClear = "No review date"

        static let summaryHeading = "What the patient reads"
        static let summaryIntro = "In your own words, addressed to them. Puffley shows this at the top of their plan."
        static let summaryPrompt = "You've agreed to…"

        static let clinicianHeading = "Your name"
        static let clinicianPrompt = "Dr A. Chen"
        static let clinicianNote = "Shown to the patient as the author of this plan."

        static let readTranscript = "Read the full transcript"

        static func kindLabel(_ kind: ContinuityPlan.Intervention.Kind) -> String {
            switch kind {
            case .delay:     return "Hold off"
            case .breathing: return "Breathing"
            case .walk:      return "A walk"
            case .water:     return "A drink"
            case .reflect:   return "Reflect"
            case .other:     return "Something else"
            }
        }

        static func actionLabel(_ action: ContinuityPlan.EscalationRule.Action) -> String {
            switch action {
            case .bookAppointment:  return "Book an appointment"
            case .contactClinician: return "Get in touch with you"
            case .seekSupport:      return "Reach out for support"
            }
        }

        static func remaining(_ n: Int) -> String {
            n < 0 ? "\(-n) characters too many" : "\(n) characters left"
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}


#if DEBUG
#Preview("Review") {
    let state = ClinicSessionState(clinicianName: "Dr Amara Chen")
    state.startBlankDraft()
    return DraftReviewView(state: state)
}
#endif
