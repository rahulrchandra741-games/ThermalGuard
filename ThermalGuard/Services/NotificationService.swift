import Foundation
import UserNotifications

@MainActor
final class NotificationService: NSObject, ObservableObject {
    nonisolated static let categoryIdentifier = "THERMAL_ALERT_CATEGORY"
    nonisolated static let snooze15ActionID = "SNOOZE_15_MIN"

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var lastNotificationError: String?

    var onSnoozeRequested: ((TimeInterval) -> Void)?

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        registerCategories()
        Task {
            await refreshAuthorizationStatus()
        }
    }

    private func registerCategories() {
        let snoozeAction = UNNotificationAction(
            identifier: Self.snooze15ActionID,
            title: "Snooze Non-Critical 15m",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [snoozeAction],
            intentIdentifiers: []
        )
        center.setNotificationCategories([category])
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            lastNotificationError = nil
            return granted
        } catch {
            lastNotificationError = error.localizedDescription
            await refreshAuthorizationStatus()
            return false
        }
    }

    func sendThermalAlert(_ decision: ThermalDecision) {
        let content = UNMutableNotificationContent()
        content.title = decision.title
        content.body = decision.body
        content.sound = .default
        content.interruptionLevel = .active
        content.categoryIdentifier = Self.categoryIdentifier

        let identifier = "thermalguard.\(decision.targetLevel.rawValue).\(Int(Date().timeIntervalSince1970))"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                self?.lastNotificationError = error.localizedDescription
            }
        }
    }

    func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "ThermalGuard Test Alert"
        content.body = "Alerts are active. Hold notification to snooze non-critical alerts for 15 minutes during matches."
        content.sound = .default
        content.interruptionLevel = .active
        content.categoryIdentifier = Self.categoryIdentifier

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "thermalguard.test.\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                self?.lastNotificationError = error.localizedDescription
            }
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if response.actionIdentifier == Self.snooze15ActionID {
            await MainActor.run {
                self.onSnoozeRequested?(15 * 60)
            }
        }
    }
}
