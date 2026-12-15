import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ThermalGuardWidgetBundle: WidgetBundle {
    var body: some Widget {
        ThermalLiveActivityWidget()
    }
}

struct ThermalLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ThermalActivityAttributes.self) { context in
            lockScreenView(state: context.state)
                .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.13))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: iconName(for: context.state.tierRaw))
                            .foregroundStyle(color(for: context.state.tierRaw))
                        Text(context.state.tierTitle)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        if context.state.isCharging {
                            Image(systemName: "bolt.fill")
                                .foregroundStyle(.green)
                        }
                        Text(batteryText(context.state.batteryPercent))
                            .font(.system(.headline, design: .rounded).monospacedDigit())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        thermalSegmentedBar(tierRaw: context.state.tierRaw)
                        HStack {
                            Text("iOS \(context.state.rawStateLabel) • \(context.state.isCharging ? "Charging" : "On Battery")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(context.state.updatedAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: iconName(for: context.state.tierRaw))
                    .foregroundStyle(color(for: context.state.tierRaw))
            } compactTrailing: {
                Text(batteryText(context.state.batteryPercent))
                    .font(.system(.caption2, design: .rounded).monospacedDigit().bold())
                    .foregroundStyle(context.state.isCharging ? .green : .white)
            } minimal: {
                Image(systemName: iconName(for: context.state.tierRaw))
                    .foregroundStyle(color(for: context.state.tierRaw))
            }
        }
    }

    @ViewBuilder
    private func lockScreenView(state: ThermalActivityAttributes.ContentState) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(color(for: state.tierRaw).opacity(0.2))
                        .frame(width: 42, height: 42)
                    Image(systemName: iconName(for: state.tierRaw))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(color(for: state.tierRaw))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Thermal: \(state.tierTitle)")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(.white)
                    Text("iOS \(state.rawStateLabel) • \(state.isCharging ? "Charging" : "On Battery")")
                        .font(.caption)
                        .foregroundStyle(.gray)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 3) {
                        if state.isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                        Text(batteryText(state.batteryPercent))
                            .font(.system(.title3, design: .rounded).bold().monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    Text(state.updatedAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.gray)
                }
            }

            thermalSegmentedBar(tierRaw: state.tierRaw)
        }
        .padding()
    }

    @ViewBuilder
    private func thermalSegmentedBar(tierRaw: String) -> some View {
        let activeSegments: Int = {
            switch tierRaw {
            case "warm": return 2
            case "critical": return 3
            default: return 1
            }
        }()
        let palette: [Color] = [.green, .orange, .red]

        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index < activeSegments ? palette[index] : Color.white.opacity(0.15))
                    .frame(height: 5)
            }
        }
    }

    private func batteryText(_ percent: Int) -> String {
        percent >= 0 ? "\(percent)%" : "--%"
    }

    private func color(for tierRaw: String) -> Color {
        switch tierRaw {
        case "warm": return .orange
        case "critical": return .red
        default: return .green
        }
    }

    private func iconName(for tierRaw: String) -> String {
        switch tierRaw {
        case "warm": return "thermometer.medium"
        case "critical": return "flame.fill"
        default: return "checkmark.shield.fill"
        }
    }
}
