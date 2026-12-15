import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var monitor: ThermalMonitorService
    @EnvironmentObject private var notifications: NotificationService
    @EnvironmentObject private var pip: PiPOverlayService
    @EnvironmentObject private var liveActivity: LiveActivityService

    private var accentColor: Color {
        switch monitor.currentLevel {
        case .normal: return .green
        case .warm: return .orange
        case .critical: return .red
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                // Subtle Apple Weather-style ambient top glow
                LinearGradient(
                    colors: [accentColor.opacity(0.16), Color(.systemGroupedBackground)],
                    startPoint: .top,
                    endPoint: .center
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        if notifications.authorizationStatus != .authorized {
                            onboardingSetupCard
                        }

                        if let snoozedUntil = monitor.snoozedUntil, snoozedUntil > Date() {
                            snoozeBanner(until: snoozedUntil)
                        }

                        heroGaugeCard
                        bentoMetricsRow
                        gamingSessionCard
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
            }
            .navigationTitle("ThermalGuard")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        HapticFeedback.impact(.light)
                        monitor.evaluateNow(recordSample: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh status")
                }
            }
        }
    }

    private var onboardingSetupCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.orange.opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: "bell.badge.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Enable Thermal Alerts")
                    .font(.subheadline.weight(.semibold))
                Text("Required for Normal, Warm & Critical notifications while gaming.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Allow") {
                HapticFeedback.impact(.light)
                Task {
                    await notifications.requestAuthorization()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func snoozeBanner(until: Date) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash.fill")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 1) {
                Text("Non-Critical Alerts Snoozed")
                    .font(.caption.weight(.semibold))
                Text("Critical alerts still notify. Resumes \(until.formatted(date: .omitted, time: .shortened)).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Resume") {
                monitor.clearSnooze()
            }
            .font(.caption.weight(.semibold))
        }
        .padding(12)
        .background(Color.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var heroGaugeCard: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Live Thermal Monitor", systemImage: "cpu")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let start = monitor.activeSessionStart {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(formatDuration(from: start, to: context.date))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(.green)
                    }
                } else {
                    Text(monitor.lastUpdatedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            ThermalGaugeView(
                level: monitor.currentLevel,
                rawStateLabel: monitor.rawState.displayLabel,
                isCharging: monitor.battery.isCharging
            )
            .padding(.vertical, 4)

            Text(monitor.currentLevel.recommendation(isCharging: monitor.battery.isCharging))
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var bentoMetricsRow: some View {
        HStack(spacing: 12) {
            // Bento Card 1: Battery & Charging Guard
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: monitor.battery.isCharging ? "battery.100.bolt" : "battery.75")
                        .foregroundStyle(monitor.battery.isCharging ? .green : .primary)
                    Text("Battery")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Text(monitor.battery.displayText)
                    .font(.system(size: 28, weight: .bold, design: .rounded))

                GeometryReader { geo in
                    let pct = max(0, min(1, Double(max(0, monitor.battery.levelPercent)) / 100.0))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.1))
                        Capsule()
                            .fill(batteryBarColor)
                            .frame(width: geo.size.width * pct)
                    }
                }
                .frame(height: 7)

                Text(batteryAdviceTag)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(monitor.battery.isCharging && monitor.currentLevel >= .warm ? .orange : .secondary)
                    .lineLimit(1)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )

            // Bento Card 2: Heat Wear Score
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "heart.text.square.fill")
                        .foregroundStyle(impactColor)
                    Text("Heat Wear")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(monitor.sessionSummary.batteryHealthImpactScore)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("/100")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(monitor.sessionSummary.batteryHealthImpactLabel)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(impactColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(impactColor)

                Text("Peak: \(monitor.sessionSummary.peakLevel.title)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private var gamingSessionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Gaming Monitor", systemImage: "gamecontroller.fill")
                    .font(.headline)
                Spacer()
                statusChip(title: "Background", isOn: pip.isKeepAliveRunning)
                statusChip(title: "Island", isOn: liveActivity.isActive)
            }

            Text(
                monitor.preferences.showFloatingPiPOverlay
                ? "Floats a compact thermal & battery pill over your game while preserving game audio."
                : "Silent Background Mode: monitors heat & sends Normal/Warm/Critical alerts with zero popup over your game."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Toggle(isOn: $monitor.preferences.showFloatingPiPOverlay) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Floating PiP Window")
                        .font(.subheadline.weight(.medium))
                    Text("Keep OFF for zero screen distraction while gaming")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.accentColor)

            if monitor.preferences.showFloatingPiPOverlay {
                PiPHostView(pipService: pip)
                    .frame(height: 98)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    if monitor.isSessionActive {
                        monitor.stopGamingMode()
                    } else {
                        monitor.startGamingMode()
                    }
                } label: {
                    Label(
                        monitor.isSessionActive ? "Stop Monitor" : "Start Gaming Monitor",
                        systemImage: monitor.isSessionActive ? "stop.fill" : "play.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(monitor.isSessionActive ? .red : .accentColor)

                if monitor.isSessionActive {
                    Button {
                        monitor.snoozeAlerts(for: 15 * 60)
                    } label: {
                        Image(systemName: "bell.slash")
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Snooze non-critical alerts for 15 minutes")
                }
            }

            if let error = pip.lastError ?? liveActivity.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var batteryBarColor: Color {
        if monitor.battery.isCharging && monitor.currentLevel >= .warm {
            return .orange
        }
        return monitor.battery.isCharging ? .green : .blue
    }

    private var batteryAdviceTag: String {
        if monitor.battery.isCharging && monitor.currentLevel >= .warm {
            return "Unplug recommended"
        }
        return monitor.battery.chargingLabel
    }

    private var impactColor: Color {
        switch monitor.sessionSummary.batteryHealthImpactScore {
        case 0..<20: return .green
        case 20..<50: return .orange
        default: return .red
        }
    }

    private func statusChip(title: String, isOn: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isOn ? Color.green : Color.secondary.opacity(0.35))
                .frame(width: 6, height: 6)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isOn ? .primary : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private func formatDuration(from start: Date, to now: Date) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(start)))
        let hours = elapsed / 3600
        let mins = (elapsed % 3600) / 60
        let secs = elapsed % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}
