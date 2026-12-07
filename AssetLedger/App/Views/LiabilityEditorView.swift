import SwiftUI

struct LiabilityEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let liability: Liability?
    let onSave: (Liability) -> Void

    @State private var name: String
    @State private var term: LiabilityTerm
    @State private var amountText: String
    @State private var note: String
    @State private var error: String?

    init(liability: Liability?, onSave: @escaping (Liability) -> Void) {
        self.liability = liability
        self.onSave = onSave
        _name = State(initialValue: liability?.name ?? "")
        _term = State(initialValue: liability?.term ?? .shortTerm)
        _amountText = State(initialValue: liability.map { String($0.amount) } ?? "")
        _note = State(initialValue: liability?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(store.t("Name"), text: $name)
                    Picker(store.t("Term"), selection: $term) {
                        ForEach(LiabilityTerm.allCases) { item in
                            Text(item.label(store.language)).tag(item)
                        }
                    }
                    HStack {
                        Text(store.t("Amount"))
                        Spacer()
                        TextField("0", text: $amountText.groupedNumber(allowsDecimal: false))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                }
                Section {
                    TextField(store.t("Note"), text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
                if let error {
                    Section {
                        Text(store.t(error)).foregroundStyle(AppTheme.down)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .keyboardDismissOnTapOutside()
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(store.t(liability == nil ? "Add liability" : "Edit"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.t("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("Save")) { save() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = "Enter a name."
            return
        }
        guard let amount = Money.parse(amountText), amount > 0 else {
            error = "Enter a valid value."
            return
        }
        let now = ISO8601DateFormatter().string(from: Date())
        var result = liability ?? Liability(name: trimmed, term: term, amount: amount)
        result.name = trimmed
        result.term = term
        result.amount = amount
        result.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        result.updatedAt = now
        result.createdAt = liability?.createdAt ?? now
        onSave(result)
        dismiss()
    }
}
