import SwiftUI

struct ActivityEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let activity: Activity?
    let onSave: (Activity) -> Void
    let onDelete: (() -> Void)?

    @State private var date: Date
    @State private var type: ActivityType
    @State private var amountText: String
    @State private var assetID: String
    @State private var note: String
    @State private var error: String?
    @State private var showDeleteAlert = false

    init(
        activity: Activity?,
        onSave: @escaping (Activity) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.activity = activity
        self.onSave = onSave
        self.onDelete = onDelete
        _date = State(initialValue: activity.flatMap { DateText.parseISO($0.date) } ?? Date())
        _type = State(initialValue: activity?.type ?? .income)
        _amountText = State(initialValue: activity.map { String($0.amount) } ?? "")
        _assetID = State(initialValue: activity?.assetId ?? "")
        _note = State(initialValue: activity?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DateField(label: store.t("Date"), date: $date, language: store.language, style: .formRow)
                    Picker(store.t("Type"), selection: $type) {
                        ForEach(ActivityType.allCases) { item in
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
                    Picker(store.t("Asset"), selection: $assetID) {
                        Text(store.t("Optional")).tag("")
                        ForEach(store.activeAssets) { asset in
                            Text(asset.name).tag(asset.id)
                        }
                    }
                    TextField(store.t("Note"), text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let error {
                    Section {
                        Text(store.t(error)).foregroundStyle(AppTheme.down)
                    }
                }

                if activity != nil, onDelete != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteAlert = true
                        } label: {
                            Label(store.t("Delete"), systemImage: "trash")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .keyboardDismissOnTapOutside()
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(store.t(activity == nil ? "Add activity" : "Edit"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.t("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("Save")) { save() }
                        .fontWeight(.semibold)
                }
            }
            .alert(store.t("Delete activity?"), isPresented: $showDeleteAlert) {
                Button(store.t("Delete"), role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button(store.t("Cancel"), role: .cancel) {}
            } message: {
                Text(String(
                    format: store.t("Delete %@? This cannot be undone."),
                    activity?.type.label(store.language) ?? ""
                ))
            }
        }
    }

    private func save() {
        guard let amount = Money.parse(amountText), amount > 0 else {
            error = "Enter a valid value."
            return
        }
        let now = ISO8601DateFormatter().string(from: Date())
        var result = activity ?? Activity(date: DateText.iso(date), type: type, amount: amount)
        result.date = DateText.iso(date)
        result.type = type
        result.amount = amount
        result.assetId = assetID.isEmpty ? nil : assetID
        result.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        result.createdAt = activity?.createdAt ?? now
        onSave(result)
        dismiss()
    }
}
