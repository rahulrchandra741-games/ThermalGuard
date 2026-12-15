import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var monitor: ThermalMonitorService
    @EnvironmentObject private var notifications: NotificationService

    private let cooldownOptions: [TimeInterval] = [60, 120, 300]
    private let chargeGuardOptions: [Int] = [0, 75, 80, 85]

    var body: some View {
        NavigationStack {
            Form {
                Section("Notifications & Alerts") {
                    HStack {
                        Label("Permission Status", systemImage: "bell.badge")
                        Spacer()
                        Text(statusLabel)
                            .foregroundStyle(notifications.authorizationStatus == .authorized ? .green : .secondary)
                    }

                    if notifications.authorizationStatus == .notDetermined {
                        Button("Allow Notifications") {
                            Task {
                                await notifications.requestAuthorization()
                            }
                        }
                    }

                    Button("Send Test Notification") {
                        HapticFeedback.impact(.light)
                        Task {
                            if notifications.authorizationStatus == .notDetermined {
                                _ = await notifications.requestAuthorization()
                            }
                            notifications.sendTestNotification()
                        }
                    }

                    if let snoozedUntil = monitor.snoozedUntil, snoozedUntil > Date() {
                        HStack {
                            Text("Snoozed Until \(snoozedUntil.formatted(date: .omitted, time: .shortened))")
                                .foregroundStyle(.indigo)
                            Spacer()
                            Button("Resume") {
                                monitor.clearSnooze()
                            }
                        }
                    } else {
                        Button("Snooze Non-Critical Alerts (15 min)") {
                            monitor.snoozeAlerts(for: 15 * 60)
                        }
                    }

                    if notifications.authorizationStatus == .denied {
                        Button("Open iOS Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                Section("Thermal Sensitivity & Battery Health") {
                    Picker("Anti-Spam Cooldown", selection: $monitor.preferences.cooldownSeconds) {
                        ForEach(cooldownOptions, id: \.self) { seconds in
                            Text("\(Int(seconds)) seconds").tag(seconds)
                        }
                    }

                    Picker("Hot-Charging Charge Guard", selection: $monitor.preferences.hotChargingThresholdPercent) {
                        ForEach(chargeGuardOptions, id: \.self) { threshold in
                            Text(threshold == 0 ? "Off" : "\(threshold)% & Warm/Critical").tag(threshold)
                        }
                    }

                    Toggle(
                        "Treat iOS \"Serious\" as Critical",
                        isOn: $monitor.preferences.treatSeriousAsCritical
                    )

                    Toggle(
                        "Warm Alerts Only When Charging",
                        isOn: $monitor.preferences.alertOnlyWhenChargingForWarm
                    )

                    Toggle(
                        "Show Floating PiP Window",
                        isOn: $monitor.preferences.showFloatingPiPOverlay
                    )

                    Toggle(
                        "Notify When Cooled Back Down",
                        isOn: $monitor.preferences.notifyOnCoolDown
                    )
                }

                Section("Battery Longevity Tips") {
                    Label("Avoid fast-charging while playing heavy 3D games.", systemImage: "bolt.slash.fill")
                        .font(.caption)
                    Label("Remove thick cases during sustained Critical heat.", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.caption)
                    Label("Unplugging around 80% when Warm reduces lithium-ion wear.", systemImage: "battery.75")
                        .font(.caption)
                }

                Section("About iOS Thermal Monitoring") {
                    Text("Apple restricts third-party iOS apps from reading exact CPU or battery temperatures in °C. ThermalGuard uses Apple's official ProcessInfo thermal states (Nominal, Fair, Serious, Critical) mapped to Normal, Warm, and Critical alongside battery charging state.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var statusLabel: String {
        switch notifications.authorizationStatus {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not Asked"
        case .provisional: return "Provisional"
        case .ephemeral: return "Ephemeral"
        @unknown default: return "Unknown"
        }
    }
}
