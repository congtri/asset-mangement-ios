import SwiftUI
import Charts

struct AllocationBreakdown: View {
    let slices: [AllocationSlice]
    let total: Int
    let language: AppLanguage
    var diameter: CGFloat = 170
    @Binding var selectedGroup: AssetGroup?

    @Environment(\.colorScheme) private var scheme

    private var positiveSlices: [AllocationSlice] {
        slices.filter { $0.value > 0 }
    }

    private var selectedSlice: AllocationSlice? {
        positiveSlices.first { $0.group == selectedGroup }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            donut
            legend
        }
        .onChange(of: slices) { _, _ in
            if let selectedGroup,
               !positiveSlices.contains(where: { $0.group == selectedGroup }) {
                self.selectedGroup = nil
            }
        }
    }

    private var donut: some View {
        Chart(positiveSlices) { slice in
            SectorMark(
                angle: .value("Value", slice.value),
                innerRadius: .ratio(0.66),
                angularInset: 2
            )
            .cornerRadius(3)
            .foregroundStyle(Color(hex: slice.group.colorHex))
            .opacity(selectedGroup == nil || selectedGroup == slice.group ? 1 : 0.35)
        }
        .chartLegend(.hidden)
        .frame(width: diameter, height: diameter)
        .overlay {
            VStack(spacing: 1) {
                Text(L10n.text("Total assets", language))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                MoneyText(value: total, language: language, size: 13, weight: .bold, compact: true)
            }
            .allowsHitTesting(false)
        }
        .overlay {
            selectionOverlay
        }
        .overlay {
            if let selectedSlice {
                GeometryReader { geometry in
                    let mid = midAngle(for: selectedSlice)
                    let radius = diameter * 0.30
                    let x = geometry.size.width / 2 + cos(mid) * radius
                    let y = geometry.size.height / 2 + sin(mid) * radius
                    tooltip(selectedSlice)
                        .position(x: x, y: y)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedGroup = nil
                            }
                        }
                }
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(positiveSlices) { slice in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selectedGroup = selectedGroup == slice.group ? nil : slice.group
                    }
                } label: {
                    HStack(spacing: 7) {
                        GroupDot(group: slice.group, size: 8)
                        Text(slice.group.label(language))
                            .font(.caption)
                            .foregroundStyle(selectedGroup == slice.group ? AppTheme.ink(scheme) : AppTheme.muted(scheme))
                        Spacer(minLength: 6)
                        Text(Money.percent(slice.share, language))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.ink(scheme))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        selectedGroup == slice.group
                            ? AppTheme.surface2(scheme)
                            : Color.clear
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var selectionOverlay: some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .highPriorityGesture(
                    SpatialTapGesture()
                        .onEnded { event in
                            handleTap(at: event.location, in: geometry.size)
                        }
                )
        }
    }

    private func handleTap(at point: CGPoint, in size: CGSize) {
        guard total > 0, !positiveSlices.isEmpty else { return }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = sqrt(dx * dx + dy * dy)
        let outer = min(size.width, size.height) / 2
        let inner = outer * 0.66
        guard distance >= inner * 0.92, distance <= outer * 1.03 else {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedGroup = nil
            }
            return
        }

        var angle = atan2(dy, dx) + Double.pi / 2
        if angle < 0 { angle += 2 * Double.pi }
        let target = Double(total) * (angle / (2 * Double.pi))
        withAnimation(.easeInOut(duration: 0.15)) {
            selectedGroup = group(atValue: target)
        }
    }

    private func tooltip(_ slice: AllocationSlice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(slice.group.label(language))
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.ink(scheme))
            MoneyText(value: slice.value, language: language, size: 13, weight: .bold, color: AppTheme.ink(scheme))
            Text(Money.percent(slice.share, language))
                .font(.caption2)
                .foregroundStyle(AppTheme.muted(scheme))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppTheme.line(scheme), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        .fixedSize()
    }

    private func group(atValue value: Double) -> AssetGroup? {
        var cumulative = 0.0
        for slice in positiveSlices {
            cumulative += Double(slice.value)
            if value <= cumulative {
                return slice.group
            }
        }
        return positiveSlices.last?.group
    }

    private func midAngle(for slice: AllocationSlice) -> Double {
        let denominator = max(1, total)
        var cumulative = 0.0
        for item in positiveSlices {
            if item.group == slice.group {
                let start = cumulative / Double(denominator)
                let share = Double(item.value) / Double(denominator)
                return -Double.pi / 2 + (start + share / 2) * 2 * Double.pi
            }
            cumulative += Double(item.value)
        }
        return -Double.pi / 2
    }
}
