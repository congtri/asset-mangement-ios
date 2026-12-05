import SwiftUI

struct ActivityView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var typeFilter: ActivityType?
    @State private var editorTarget: ActivityEditorTarget?
    @State private var pendingDelete: Activity?

    private var filtered: [Activity] {
        store.data.activities
            .filter { typeFilter == nil || $0.type == typeFilter }
            .sorted { $0.date > $1.date || ($0.date == $1.date && $0.createdAt > $1.createdAt) }
    }

    private var grouped: [(String, [Activity])] {
        let groups = Dictionary(grouping: filtered) { String($0.date.prefix(7)) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    private var quarterFlows: Flows {
        guard let start = Periods.periodStart(store.currentPeriod),
              let end = Periods.periodEnd(store.currentPeriod) else {
            return Flows()
        }
        return LedgerMath.flowsBetween(store.data.activities, start: start, end: end)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                Text(Periods.periodLabel(store.currentPeriod, store.language))
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    StatTile(label: store.t("Income"), value: Money.format(quarterFlows.income, store.language, compact: true))
                    StatTile(label: store.t("Expense"), value: Money.format(quarterFlows.expenses, store.language, compact: true))
                    StatTile(label: store.t("Savings"), value: Money.format(quarterFlows.income - quarterFlows.expenses - quarterFlows.interestPaid, store.language, compact: true))
                }

                if filtered.isEmpty {
                    EmptyStateCard(
                        icon: "waveform.path.ecg",
                        title: store.t("No activities yet"),
                        message: store.t("Income − expenses − interest paid"),
                        actionTitle: store.t("Add activity")
                    ) {
                        editorTarget = .new
                    }
                } else {
                    ForEach(grouped, id: \.0) { month, activities in
                        AppCard(padding: 0) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(DateText.monthHeader(month + "-01", store.language))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.muted(scheme))
                                    .textCase(.uppercase)
                                    .padding(.horizontal, 18)
                                    .padding(.top, 14)
                                    .padding(.bottom, 4)
                                ForEach(activities) { activity in
                                    ActivityRow(
                                        activity: activity,
                                        language: store.language,
                                        assetName: store.data.assets.first { $0.id == activity.assetId }?.name,
                                        onEdit: { editorTarget = .edit(activity) },
                                        onDelete: { pendingDelete = activity }
                                    )
                                    if activity.id != activities.last?.id {
                                        Divider().padding(.leading, 62)
                                    }
                                }
                            }
                            .padding(.bottom, 8)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Activity"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(store.t("All")) { typeFilter = nil }
                    Divider()
                    ForEach(ActivityType.allCases) { type in
                        Button(type.label(store.language)) { typeFilter = type }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel(store.t("Filter"))
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editorTarget = .new
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(store.t("Add activity"))
            }
        }
        .sheet(item: $editorTarget) { target in
            ActivityEditorView(
                activity: target.activity,
                onSave: { activity in
                    store.upsertActivity(activity)
                    editorTarget = nil
                },
                onDelete: {
                    if let activity = target.activity {
                        store.deleteActivity(activity.id)
                    }
                    editorTarget = nil
                }
            )
        }
        .alert(
            store.t("Delete activity?"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { activity in
            Button(store.t("Delete"), role: .destructive) {
                store.deleteActivity(activity.id)
                pendingDelete = nil
            }
            Button(store.t("Cancel"), role: .cancel) { pendingDelete = nil }
        } message: { activity in
            Text("\(activity.type.label(store.language)) · \(DateText.short(activity.date, store.language))")
        }
    }
}
