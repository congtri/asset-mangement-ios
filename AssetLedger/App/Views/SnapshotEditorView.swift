import SwiftUI

struct SnapshotEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let snapshot: Snapshot?
    let onSave: (String, GroupTotals, Int, String?) -> Void

    @State private var year: Int
    @State private var quarter: Int
    @State private var groupTexts: [AssetGroup: String]
    @State private var liabilityText: String
    @State private var note: String
    @State private var error: String?

    private let years: [Int]

    init(snapshot: Snapshot?, onSave: @escaping (String, GroupTotals, Int, String?) -> Void) {
        self.snapshot = snapshot
        self.onSave = onSave
        let current = Calendar.current.component(.year, from: Date())
        let parts = snapshot.flatMap { Periods.quarterAndYear($0.period) }
        _year = State(initialValue: parts?.year ?? current)
        _quarter = State(initialValue: parts?.quarter ?? ((Calendar.current.component(.month, from: Date()) - 1) / 3 + 1))
        var texts: [AssetGroup: String] = [:]
        for group in AssetGroup.allCases {
            let value = snapshot?.groups[group] ?? 0
            texts[group] = value == 0 ? "" : String(value)
        }
        _groupTexts = State(initialValue: texts)
        _liabilityText = State(initialValue: snapshot?.liabilities.map { $0 == 0 ? "" : String($0) } ?? "")
        _note = State(initialValue: snapshot?.note ?? "")
        years = Array((current - 12)...(current + 1)).reversed()
    }

    private var period: String {
        Periods.periodFromParts(year: year, quarter: quarter)
    }

    private var totals: GroupTotals {
        var result = GroupTotals()
        for group in AssetGroup.allCases {
            result[group] = Money.parse(groupTexts[group] ?? "") ?? 0
        }
        return result
    }

    private var liabilities: Int { Money.parse(liabilityText) ?? 0 }

    private var existing: Bool {
        store.data.snapshots.contains { $0.period == period && $0.id != snapshot?.id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(store.t("Year"), selection: $year) {
                        ForEach(years, id: \.self) { value in
                            Text("\(value)").tag(value)
                        }
                    }
                    Picker(store.t("Quarter"), selection: $quarter) {
                        ForEach(1...4, id: \.self) { value in
                            Text(store.language == .vi ? "Quý \(value)" : "Q\(value)").tag(value)
                        }
                    }
                    HStack {
                        Text(store.t("Period"))
                        Spacer()
                        Text(Periods.periodLabel(period, store.language))
                            .foregroundStyle(AppTheme.muted(scheme))
                    }
                } footer: {
                    if existing {
                        Text(store.t("A snapshot for this period already exists."))
                            .foregroundStyle(AppTheme.down)
                    }
                }

                Section(store.t("Total assets")) {
                    ForEach(AssetGroup.allCases) { group in
                        HStack {
                            GroupDot(group: group, size: 8)
                            Text(group.label(store.language))
                            Spacer()
                            TextField("0", text: Binding(
                                get: { groupTexts[group] ?? "" },
                                set: { groupTexts[group] = $0 }
                            ).groupedNumber(allowsDecimal: false))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(maxWidth: 180)
                        }
                    }
                }

                Section {
                    HStack {
                        Text(store.t("Total liabilities"))
                        Spacer()
                        TextField("0", text: $liabilityText.groupedNumber(allowsDecimal: false))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(maxWidth: 180)
                    }
                    HStack {
                        Text(store.t("Total net worth"))
                            .fontWeight(.semibold)
                        Spacer()
                        MoneyText(value: totals.total - liabilities, language: store.language, size: 16, weight: .bold)
                    }
                    TextField(store.t("Note"), text: $note, axis: .vertical)
                        .lineLimit(2...4)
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
            .navigationTitle(store.t(snapshot == nil ? "Add past period" : "Edit snapshot"))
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
        guard totals.total > 0 else {
            error = "Enter at least one group total."
            return
        }
        guard liabilities >= 0 else {
            error = "Enter a valid liability amount."
            return
        }
        if existing {
            error = "A snapshot for this period already exists."
            return
        }
        onSave(
            period,
            totals,
            liabilities,
            note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        )
        dismiss()
    }
}
