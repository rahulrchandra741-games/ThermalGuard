import ActivityKit
import Foundation

@MainActor
final class LiveActivityService: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var lastError: String?

    private var currentActivity: Activity<ThermalActivityAttributes>?

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func start(
        level: AppThermalLevel,
        rawStateLabel: String,
        battery: BatterySnapshot
    ) {
        lastError = nil
        guard areActivitiesEnabled else {
            lastError = "Live Activities are disabled in iOS Settings (or widget extension was stripped)."
            return
        }

        if currentActivity != nil {
            update(level: level, rawStateLabel: rawStateLabel, battery: battery)
            return
        }

        let attributes = ThermalActivityAttributes(sessionStartedAt: Date())
        let state = makeContentState(level: level, rawStateLabel: rawStateLabel, battery: battery)

        do {
            let activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
            )
            currentActivity = activity
            isActive = true
        } catch {
            lastError = error.localizedDescription
            isActive = false
        }
    }

    func update(
        level: AppThermalLevel,
        rawStateLabel: String,
        battery: BatterySnapshot
    ) {
        guard let activity = currentActivity else { return }
        let state = makeContentState(level: level, rawStateLabel: rawStateLabel, battery: battery)

        Task {
            await activity.update(
                ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
            )
        }
    }

    func end() {
        guard let activity = currentActivity else {
            isActive = false
            return
        }

        let finalState = activity.content.state
        currentActivity = nil
        isActive = false

        Task {
            await activity.end(
                ActivityContent(state: finalState, staleDate: nil),
                dismissalPolicy: .immediate
            )
        }
    }

    private func makeContentState(
        level: AppThermalLevel,
        rawStateLabel: String,
        battery: BatterySnapshot
    ) -> ThermalActivityAttributes.ContentState {
        ThermalActivityAttributes.ContentState(
            tierRaw: level.rawValue,
            tierTitle: level.title,
            rawStateLabel: rawStateLabel,
            batteryPercent: battery.levelPercent,
            isCharging: battery.isCharging,
            updatedAt: Date()
        )
    }
}
