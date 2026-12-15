import Foundation

enum AppThermalLevel: String, Codable, Comparable, CaseIterable, Sendable {
    case normal
    case warm
    case critical

    var severity: Int {
        switch self {
        case .normal: return 0
        case .warm: return 1
        case .critical: return 2
        }
    }

    static func < (lhs: AppThermalLevel, rhs: AppThermalLevel) -> Bool {
        lhs.severity < rhs.severity
    }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .warm: return "Warm"
        case .critical: return "Critical"
        }
    }

    var shortBadge: String {
        switch self {
        case .normal: return "NORMAL"
        case .warm: return "WARM"
        case .critical: return "CRITICAL"
        }
    }

    var gaugeProgress: Double {
        switch self {
        case .normal: return 0.25
        case .warm: return 0.62
        case .critical: return 0.95
        }
    }

    func recommendation(isCharging: Bool) -> String {
        switch (self, isCharging) {
        case (.normal, true):
            return "Safe temperature while charging. Keep airflow clear if gaming."
        case (.normal, false):
            return "Optimal thermal headroom for sustained gaming performance."
        case (.warm, true):
            return "Warm while plugged in. Unplugging the charger reduces lithium-ion heat wear."
        case (.warm, false):
            return "Warming up. Lowering brightness or capping FPS at 60 helps stabilize heat."
        case (.critical, true):
            return "Critical heat while charging! Unplug cable and pause gaming immediately."
        case (.critical, false):
            return "Critical heat detected! Pause gaming and remove thick cases to cool down."
        }
    }
}

struct BatterySnapshot: Equatable, Codable, Sendable {
    let levelPercent: Int
    let isCharging: Bool
    let isFull: Bool

    var displayText: String {
        guard levelPercent >= 0 else { return "--%" }
        return "\(levelPercent)%"
    }

    var chargingLabel: String {
        if isFull { return "Charged" }
        return isCharging ? "Charging" : "On Battery"
    }
}

struct ThermalPreferences: Equatable, Codable, Sendable {
    var cooldownSeconds: TimeInterval = 120
    var coolDownDebounceSeconds: TimeInterval = 30
    var treatSeriousAsCritical: Bool = true
    var notifyOnCoolDown: Bool = true
    var alertOnlyWhenChargingForWarm: Bool = false
    var hotChargingThresholdPercent: Int = 80 // 0 disables the charge-cap guard
    var showFloatingPiPOverlay: Bool = false

    init(
        cooldownSeconds: TimeInterval = 120,
        coolDownDebounceSeconds: TimeInterval = 30,
        treatSeriousAsCritical: Bool = true,
        notifyOnCoolDown: Bool = true,
        alertOnlyWhenChargingForWarm: Bool = false,
        hotChargingThresholdPercent: Int = 80,
        showFloatingPiPOverlay: Bool = false
    ) {
        self.cooldownSeconds = cooldownSeconds
        self.coolDownDebounceSeconds = coolDownDebounceSeconds
        self.treatSeriousAsCritical = treatSeriousAsCritical
        self.notifyOnCoolDown = notifyOnCoolDown
        self.alertOnlyWhenChargingForWarm = alertOnlyWhenChargingForWarm
        self.hotChargingThresholdPercent = hotChargingThresholdPercent
        self.showFloatingPiPOverlay = showFloatingPiPOverlay
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cooldownSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .cooldownSeconds) ?? 120
        coolDownDebounceSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .coolDownDebounceSeconds) ?? 30
        treatSeriousAsCritical = try c.decodeIfPresent(Bool.self, forKey: .treatSeriousAsCritical) ?? true
        notifyOnCoolDown = try c.decodeIfPresent(Bool.self, forKey: .notifyOnCoolDown) ?? true
        alertOnlyWhenChargingForWarm = try c.decodeIfPresent(Bool.self, forKey: .alertOnlyWhenChargingForWarm) ?? false
        hotChargingThresholdPercent = try c.decodeIfPresent(Int.self, forKey: .hotChargingThresholdPercent) ?? 80
        showFloatingPiPOverlay = try c.decodeIfPresent(Bool.self, forKey: .showFloatingPiPOverlay) ?? false
    }
}

struct ThermalDecision: Equatable, Sendable {
    let targetLevel: AppThermalLevel
    let title: String
    let body: String
    let isCoolDownAlert: Bool
    let isChargingCapAlert: Bool
}

struct ThermalLogEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let level: AppThermalLevel
    let rawStateLabel: String
    let batteryPercent: Int
    let isCharging: Bool
    let message: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: AppThermalLevel,
        rawStateLabel: String,
        batteryPercent: Int,
        isCharging: Bool,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.rawStateLabel = rawStateLabel
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.message = message
    }
}

struct ThermalSamplePoint: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let rawSeverity: Int // 0 = Nominal, 1 = Fair, 2 = Serious, 3 = Critical
    let level: AppThermalLevel
    let batteryPercent: Int
    let isCharging: Bool

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        rawSeverity: Int,
        level: AppThermalLevel,
        batteryPercent: Int,
        isCharging: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.rawSeverity = rawSeverity
        self.level = level
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
    }
}

struct ThermalSessionSummary: Equatable, Sendable {
    let totalSamples: Int
    let normalRatio: Double
    let warmRatio: Double
    let criticalRatio: Double
    let peakLevel: AppThermalLevel
    let warmWhileChargingCount: Int
    let batteryHealthImpactLabel: String
    let batteryHealthImpactScore: Int // 0 (best) to 100 (highest wear risk)
}

extension ProcessInfo.ThermalState {
    var displayLabel: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    var numericSeverity: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 3
        }
    }
}
