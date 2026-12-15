import SwiftUI

@main
struct ThermalGuardApp: App {
    @StateObject private var notificationService: NotificationService
    @StateObject private var pipService: PiPOverlayService
    @StateObject private var liveActivityService: LiveActivityService
    @StateObject private var monitorService: ThermalMonitorService

    init() {
        let notifications = NotificationService()
        let pip = PiPOverlayService()
        let live = LiveActivityService()
        let monitor = ThermalMonitorService(
            notificationService: notifications,
            pipService: pip,
            liveActivityService: live
        )
        _notificationService = StateObject(wrappedValue: notifications)
        _pipService = StateObject(wrappedValue: pip)
        _liveActivityService = StateObject(wrappedValue: live)
        _monitorService = StateObject(wrappedValue: monitor)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(monitorService)
                .environmentObject(notificationService)
                .environmentObject(pipService)
                .environmentObject(liveActivityService)
        }
    }
}
