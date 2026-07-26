import SwiftUI

/// A small form to add your own craving activity — a name plus an icon. Calm and
/// minimal: the name is the only required field, and a default icon is pre-picked
/// so a person can add one in a couple of taps. Presented from Settings "During a
/// craving".
struct AddActivityForm: View {
    let onAdd: (_ label: String, _ systemImage: String) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var icon = AddActivityForm.icons[0]
    @FocusState private var nameFocused: Bool

    /// A generic, non-clinical set to choose from.
    static let icons = [
        "figure.walk", "drop", "cup.and.saucer", "book", "music.note", "leaf",
        "phone", "message", "pencil", "gamecontroller", "heart", "sparkles",
    ]

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s6) {
                        VStack(alignment: .leading, spacing: Space.s2) {
                            Text("What could you do instead?")
                                .font(Typo.subhead)
                                .foregroundStyle(Palette.inkTertiary)
                            TextField("e.g. Call a friend", text: $name)
                                .font(Typo.headline)
                                .foregroundStyle(Palette.inkPrimary)
                                .focused($nameFocused)
                                .submitLabel(.done)
                                .onSubmit(add)
                                .padding(Space.s4)
                                .background(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .fill(Palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                        .strokeBorder(Palette.hairline, lineWidth: 1)
                                )
                        }

                        VStack(alignment: .leading, spacing: Space.s3) {
                            Text("Pick an icon")
                                .font(Typo.subhead)
                                .foregroundStyle(Palette.inkTertiary)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s3), count: 4),
                                      spacing: Space.s3) {
                                ForEach(Self.icons, id: \.self) { symbol in
                                    iconCell(symbol)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.top, Space.s5)
                    .padding(.bottom, Space.s6)
                }
            }
            .navigationTitle("Add an activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(trimmed.isEmpty)
                }
            }
            .onAppear { nameFocused = true }
        }
    }

    private func iconCell(_ symbol: String) -> some View {
        let selected = symbol == icon
        return Button {
            PuffleyHaptic.selection.perform()
            icon = symbol
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(selected ? Color.white : Palette.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .fill(selected ? Palette.primary : Palette.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: selected ? 0 : 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func add() {
        guard !trimmed.isEmpty else { return }
        PuffleyHaptic.commit.perform()
        onAdd(trimmed, icon)
    }
}

#Preview("Add activity") {
    AddActivityForm(onAdd: { _, _ in }, onCancel: {})
}
