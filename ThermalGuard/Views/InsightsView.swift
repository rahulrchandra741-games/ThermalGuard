import Charts
import SwiftUI

struct InsightsView: View {
    @EnvironmentObject private var monitor: ThermalMonitorService

    @State private var selectedFilter: LogFilter = .all

    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case warnings = "Warnings"
        case charging = "Charging"

        var id: String { rawValue }
    }

    private var filteredLogs: [ThermalLogEntry] {
        switch selectedFilter {
        case .all:
            return monitor.logs
        case .warnings:
            return monitor.logs.filter { $0.level >= .warm }
        case .charging:
            return monitor.logs.filter { $0.isCharging }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    thermalTimelineCard
                    distributionCard
                    eventHistoryCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Insights")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !monitor.logs.isEmpty || !monitor.samples.isEmpty {
                        Button("Reset", role: .destructive) {
                            monitor.clearHistory()
                        }
                    }
                }
            }
        }
    }

    private var thermalTimelineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Thermal Timeline")
                        .font(.headline)
                    Text("\(monitor.samples.count) recorded samples")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(monitor.sessionSummary.batteryHealthImpactLabel)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(impactColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(impactColor)
            }

            if monitor.samples.count < 2 {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Collecting thermal samples…")
                        .font(.subheadline.weight(.medium))
                    Text("Keep monitoring active while gaming or charging to visualize heat transitions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 170)
            } else {
                Chart(monitor.samples) { point in
                    AreaMark(
                        x: .value("Time", point.timestamp),
                        y: .value("State", point.rawSeverity)
                    )
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.red.opacity(0.35), .orange.opacity(0.22), .green.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", point.timestamp),
                        y: .value("State", point.rawSeverity)
                    )
                    .interpolationMethod(.stepEnd)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Color.orange)

                    RuleMark(y: .value("Warm", 1))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Color.orange.opacity(0.35))
                }
                .chartYScale(domain: 0...3)
                .chartYAxis {
                    AxisMarks(values: [0, 1, 2, 3]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let severity = value.as(Int.self) {
                                Text(label(for: severity))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 185)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var distributionCard: some View {
        let summary = monitor.sessionSummary
        return VStack(alignment: .leading, spacing: 12) {
            Text("Thermal Distribution")
                .font(.headline)

            GeometryReader { geo in
                HStack(spacing: 3) {
                    if summary.normalRatio > 0 {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.green)
                            .frame(width: max(6, geo.size.width * summary.normalRatio))
                    }
                    if summary.warmRatio > 0 {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.orange)
                            .frame(width: max(6, geo.size.width * summary.warmRatio))
                    }
                    if summary.criticalRatio > 0 {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.red)
                            .frame(width: max(6, geo.size.width * summary.criticalRatio))
                    }
                }
            }
            .frame(height: 12)

            HStack {
                legendItem(title: "Normal", pct: summary.normalRatio, color: .green)
                Spacer()
                legendItem(title: "Warm", pct: summary.warmRatio, color: .orange)
                Spacer()
                legendItem(title: "Critical", pct: summary.criticalRatio, color: .red)
            }

            if summary.warmWhileChargingCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.trianglebadge.exclamationmark.fill")
                        .foregroundStyle(.orange)
                    Text("\(summary.warmWhileChargingCount) samples were Warm or Critical while charging.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var eventHistoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Event Timeline")
                    .font(.headline)
                Spacer()
                Picker("Filter", selection: $selectedFilter) {
                    ForEach(LogFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
            }

            if filteredLogs.isEmpty {
                Text("No matching events recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ForEach(filteredLogs.prefix(25)) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(color(for: entry.level))
                            .frame(width: 9, height: 9)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.message)
                                .font(.subheadline.weight(.medium))
                            Text("\(entry.timestamp.formatted(date: .omitted, time: .shortened)) • iOS \(entry.rawStateLabel) • \(entry.batteryPercent >= 0 ? "\(entry.batteryPercent)%" : "--%")\(entry.isCharging ? " ⚡" : "")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func legendItem(title: String, pct: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text("\(title) \(Int((pct * 100).rounded()))%")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private var impactColor: Color {
        switch monitor.sessionSummary.batteryHealthImpactScore {
        case 0..<20: return .green
        case 20..<50: return .orange
        default: return .red
        }
    }

    private func label(for severity: Int) -> String {
        switch severity {
        case 0: return "Norm"
        case 1: return "Warm"
        case 2: return "Ser"
        default: return "Crit"
        }
    }

    private func color(for level: AppThermalLevel) -> Color {
        switch level {
        case .normal: return .green
        case .warm: return .orange
        case .critical: return .red
        }
    }
}
