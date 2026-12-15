import Foundation
import UIKit

@MainActor
final class ThermalMonitorService: ObservableObject {
    @Published private(set) var currentLevel: AppThermalLevel = .normal
    @Published private(set) var rawState: ProcessInfo.ThermalState = .nominal
    @Published private(set) var battery: BatterySnapshot = BatterySnapshot(
        levelPercent: 100,
        isCharging: false,
        isFull: false
    )
    @Published private(set) var logs: [ThermalLogEntry] = []
    @Published private(set) var samples: [ThermalSamplePoint] = []
    @Published private(set) var sessionSummary: ThermalSessionSummary = ThermalAnalytics.summarize(samples: [])
    @Published private(set) var lastUpdatedAt: Date = Date()
    @Published private(set) var activeSessionStart: Date?
    @Published private(set) var snoozedUntil: Date?
    @Published var preferences: ThermalPreferences {
        didSet {
            savePreferences()
            if oldValue.showFloatingPiPOverlay != preferences.showFloatingPiPOverlay, isSessionActive {
                pipService.setFloatingPiPEnabled(preferences.showFloatingPiPOverlay)
            }
            evaluateNow(recordSample: false)
        }
    }

    let notificationService: NotificationService
    let pipService: PiPOverlayService
    let liveActivityService: LiveActivityService

    private var engine = ThermalStateEngine()
    private var pollTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var lastSampleRecordedAt: Date?

    private let prefsKey = "thermalguard.preferences.v2"
    private let logsKey = "thermalguard.logs.v1"
    private let samplesKey = "thermalguard.samples.v1"

    init(
        notificationService: NotificationService,
        pipService: PiPOverlayService,
        liveActivityService: LiveActivityService
    ) {
        self.notificationService = notificationService
        self.pipService = pipService
        self.liveActivityService = liveActivityService
        self.preferences = Self.loadPreferences(key: prefsKey)
        self.logs = Self.loadLogs(key: logsKey)
        self.samples = Self.loadSamples(key: samplesKey)
        self.sessionSummary = ThermalAnalytics.summarize(samples: self.samples)

        notificationService.onSnoozeRequested = { [weak self] duration in
            self?.snoozeAlerts(for: duration)
        }

        UIDevice.current.isBatteryMonitoringEnabled = true
        registerSystemObservers()
        startPollingTimer()
        evaluateNow(recordSample: true)
    }

    deinit {
        pollTimer?.invalidate()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var isSessionActive: Bool {
        activeSessionStart != nil || pipService.isPiPActive || pipService.isKeepAliveRunning
    }

    func evaluateNow(recordSample: Bool = true) {
        let now = Date()
        let thermal = ProcessInfo.processInfo.thermalState
        let batterySnapshot = readBatterySnapshot()

        let previousLevel = currentLevel
        rawState = thermal
        battery = batterySnapshot
        lastUpdatedAt = now

        let mapped = ThermalStateEngine.mapThermalLevel(
            thermal,
            treatSeriousAsCritical: preferences.treatSeriousAsCritical
        )
        currentLevel = mapped

        if let decision = engine.evaluate(
            rawState: thermal,
            battery: batterySnapshot,
            preferences: preferences,
            now: now
        ) {
            notificationService.sendThermalAlert(decision)
            appendLog(
                level: decision.targetLevel,
                rawStateLabel: thermal.displayLabel,
                battery: batterySnapshot,
                message: decision.title
            )
            if decision.targetLevel == .critical {
                HapticFeedback.notify(.warning)
            }
        }

        snoozedUntil = engine.snoozedUntil

        let stateChanged = previousLevel != mapped
        if recordSample, shouldRecordSample(at: now, stateChanged: stateChanged) {
            appendSample(rawState: thermal, level: mapped, battery: batterySnapshot, now: now)
        }

        pipService.updateContent(level: mapped, battery: batterySnapshot, sessionStart: activeSessionStart)
        if liveActivityService.isActive {
            liveActivityService.update(
                level: mapped,
                rawStateLabel: thermal.displayLabel,
                battery: batterySnapshot
            )
        }
    }

    func startGamingMode() {
        HapticFeedback.impact(.medium)
        let start = Date()
        activeSessionStart = start
        pipService.startGamingOverlay(
            sessionStart: start,
            showPiP: preferences.showFloatingPiPOverlay
        )
        liveActivityService.start(
            level: currentLevel,
            rawStateLabel: rawState.displayLabel,
            battery: battery
        )
        let modeLabel = preferences.showFloatingPiPOverlay ? "PiP Overlay" : "Silent Background"
        appendLog(
            level: currentLevel,
            rawStateLabel: rawState.displayLabel,
            battery: battery,
            message: "Gaming monitor started (\(modeLabel))"
        )
    }

    func stopGamingMode() {
        HapticFeedback.impact(.light)
        activeSessionStart = nil
        pipService.stopGamingOverlay()
        liveActivityService.end()
        appendLog(
            level: currentLevel,
            rawStateLabel: rawState.displayLabel,
            battery: battery,
            message: "Gaming monitor stopped"
        )
    }

    func snoozeAlerts(for duration: TimeInterval) {
        engine.snooze(for: duration)
        snoozedUntil = engine.snoozedUntil
        HapticFeedback.notify(.success)
        appendLog(
            level: currentLevel,
            rawStateLabel: rawState.displayLabel,
            battery: battery,
            message: "Non-critical alerts snoozed for \(Int(duration / 60))m"
        )
    }

    func clearSnooze() {
        engine.clearSnooze()
        snoozedUntil = nil
        HapticFeedback.impact(.light)
    }

    func clearHistory() {
        logs.removeAll()
        samples.removeAll()
        sessionSummary = ThermalAnalytics.summarize(samples: [])
        UserDefaults.standard.removeObject(forKey: logsKey)
        UserDefaults.standard.removeObject(forKey: samplesKey)
        HapticFeedback.impact(.light)
    }

    private func shouldRecordSample(at now: Date, stateChanged: Bool) -> Bool {
        if stateChanged { return true }
        guard let lastSampleRecordedAt else { return true }
        // Record periodic chart points every 20 seconds to keep timeline clean and lightweight
        return now.timeIntervalSince(lastSampleRecordedAt) >= 20
    }

    private func appendSample(
        rawState: ProcessInfo.ThermalState,
        level: AppThermalLevel,
        battery: BatterySnapshot,
        now: Date
    ) {
        lastSampleRecordedAt = now
        let point = ThermalSamplePoint(
            timestamp: now,
            rawSeverity: rawState.numericSeverity,
            level: level,
            batteryPercent: battery.levelPercent,
            isCharging: battery.isCharging
        )
        samples.append(point)
        samples = ThermalAnalytics.trimAndCompress(samples: samples, maxPoints: 240)
        sessionSummary = ThermalAnalytics.summarize(samples: samples)
        saveSamples()
    }

    private func registerSystemObservers() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification
        ]

        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.evaluateNow(recordSample: true)
                }
            }
            observers.append(token)
        }
    }

    private func startPollingTimer() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateNow(recordSample: true)
            }
        }
    }

    private func readBatterySnapshot() -> BatterySnapshot {
        let device = UIDevice.current
        let rawLevel = device.batteryLevel
        let percent = rawLevel >= 0 ? Int((rawLevel * 100).rounded()) : -1
        let state = device.batteryState
        return BatterySnapshot(
            levelPercent: percent,
            isCharging: state == .charging || state == .full,
            isFull: state == .full
        )
    }

    private func appendLog(
        level: AppThermalLevel,
        rawStateLabel: String,
        battery: BatterySnapshot,
        message: String
    ) {
        let entry = ThermalLogEntry(
            level: level,
            rawStateLabel: rawStateLabel,
            batteryPercent: battery.levelPercent,
            isCharging: battery.isCharging,
            message: message
        )
        logs.insert(entry, at: 0)
        if logs.count > 60 {
            logs = Array(logs.prefix(60))
        }
        saveLogs()
    }

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: prefsKey)
        }
    }

    private func saveLogs() {
        if let data = try? JSONEncoder().encode(logs) {
            UserDefaults.standard.set(data, forKey: logsKey)
        }
    }

    private func saveSamples() {
        if let data = try? JSONEncoder().encode(samples) {
            UserDefaults.standard.set(data, forKey: samplesKey)
        }
    }

    private static func loadPreferences(key: String) -> ThermalPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(ThermalPreferences.self, from: data) else {
            return ThermalPreferences()
        }
        return decoded
    }

    private static func loadLogs(key: String) -> [ThermalLogEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ThermalLogEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func loadSamples(key: String) -> [ThermalSamplePoint] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ThermalSamplePoint].self, from: data) else {
            return []
        }
        return decoded
    }
}
