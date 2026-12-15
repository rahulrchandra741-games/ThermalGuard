import Foundation

/// Pure thermal transition engine with escalation priority, anti-spam cooldown,
/// cooling-down hysteresis, snooze support, and charging battery-health protection.
struct ThermalStateEngine: Sendable {
    private(set) var currentLevel: AppThermalLevel?
    private(set) var lastNotifiedAt: [AppThermalLevel: Date] = [:]
    private(set) var pendingCoolDownLevel: AppThermalLevel?
    private(set) var pendingCoolDownSince: Date?
    private(set) var didSendHotChargeCapAlertInSession: Bool = false
    private(set) var snoozedUntil: Date?

    static func mapThermalLevel(
        _ rawState: ProcessInfo.ThermalState,
        treatSeriousAsCritical: Bool
    ) -> AppThermalLevel {
        switch rawState {
        case .nominal:
            return .normal
        case .fair:
            return .warm
        case .serious:
            return treatSeriousAsCritical ? .critical : .warm
        case .critical:
            return .critical
        @unknown default:
            return .critical
        }
    }

    mutating func reset() {
        currentLevel = nil
        lastNotifiedAt = [:]
        pendingCoolDownLevel = nil
        pendingCoolDownSince = nil
        didSendHotChargeCapAlertInSession = false
        snoozedUntil = nil
    }

    mutating func snooze(for duration: TimeInterval, now: Date = Date()) {
        snoozedUntil = now.addingTimeInterval(duration)
    }

    mutating func clearSnooze() {
        snoozedUntil = nil
    }

    func isSnoozed(at now: Date = Date()) -> Bool {
        guard let snoozedUntil else { return false }
        return now < snoozedUntil
    }

    mutating func evaluate(
        rawState: ProcessInfo.ThermalState,
        battery: BatterySnapshot,
        preferences: ThermalPreferences,
        now: Date = Date()
    ) -> ThermalDecision? {
        let capThreshold = preferences.hotChargingThresholdPercent
        if !battery.isCharging || (capThreshold > 0 && battery.levelPercent >= 0 && battery.levelPercent < max(0, capThreshold - 2)) {
            didSendHotChargeCapAlertInSession = false
        }

        if let snoozedUntil, now >= snoozedUntil {
            self.snoozedUntil = nil
        }

        let mapped = Self.mapThermalLevel(
            rawState,
            treatSeriousAsCritical: preferences.treatSeriousAsCritical
        )

        guard let previous = currentLevel else {
            currentLevel = mapped
            if mapped != .normal && !isSnoozed(at: now) {
                if mapped == .warm && preferences.alertOnlyWhenChargingForWarm && !battery.isCharging {
                    return nil
                }
                lastNotifiedAt[mapped] = now
                return makeAlertDecision(
                    level: mapped,
                    rawState: rawState,
                    battery: battery,
                    isCoolDown: false
                )
            }
            return nil
        }

        // Case 1: Escalating to a hotter tier
        if mapped > previous {
            pendingCoolDownLevel = nil
            pendingCoolDownSince = nil
            currentLevel = mapped

            if isSnoozed(at: now) && mapped != .critical {
                return nil
            }
            if mapped == .warm && preferences.alertOnlyWhenChargingForWarm && !battery.isCharging {
                return nil
            }

            if shouldNotify(for: mapped, cooldown: preferences.cooldownSeconds, now: now) {
                lastNotifiedAt[mapped] = now
                return makeAlertDecision(
                    level: mapped,
                    rawState: rawState,
                    battery: battery,
                    isCoolDown: false
                )
            }
            return nil
        }

        // Case 2: Cooling down to a lower tier -> require stability for coolDownDebounceSeconds
        if mapped < previous {
            if pendingCoolDownLevel != mapped {
                pendingCoolDownLevel = mapped
                pendingCoolDownSince = now
                return nil
            }

            guard let since = pendingCoolDownSince,
                  now.timeIntervalSince(since) >= preferences.coolDownDebounceSeconds else {
                return nil
            }

            currentLevel = mapped
            pendingCoolDownLevel = nil
            pendingCoolDownSince = nil

            guard preferences.notifyOnCoolDown,
                  !isSnoozed(at: now),
                  shouldNotify(for: mapped, cooldown: preferences.cooldownSeconds, now: now) else {
                return nil
            }

            lastNotifiedAt[mapped] = now
            return makeAlertDecision(
                level: mapped,
                rawState: rawState,
                battery: battery,
                isCoolDown: true
            )
        }

        // Case 3: Steady at the same tier -> check hot charging threshold guard
        pendingCoolDownLevel = nil
        pendingCoolDownSince = nil

        if capThreshold > 0,
           !isSnoozed(at: now),
           battery.isCharging,
           battery.levelPercent >= capThreshold,
           mapped >= .warm,
           !didSendHotChargeCapAlertInSession {
            didSendHotChargeCapAlertInSession = true
            return ThermalDecision(
                targetLevel: mapped,
                title: "Battery Health Guard: \(battery.levelPercent)% & \(mapped.title)",
                body: "Your iPhone is \(mapped.title.lowercased()) while charging past \(capThreshold)%. Unplugging now reduces battery heat stress.",
                isCoolDownAlert: false,
                isChargingCapAlert: true
            )
        }

        return nil
    }

    private func shouldNotify(
        for level: AppThermalLevel,
        cooldown: TimeInterval,
        now: Date
    ) -> Bool {
        guard cooldown > 0, let last = lastNotifiedAt[level] else {
            return true
        }
        return now.timeIntervalSince(last) >= cooldown
    }

    private func makeAlertDecision(
        level: AppThermalLevel,
        rawState: ProcessInfo.ThermalState,
        battery: BatterySnapshot,
        isCoolDown: Bool
    ) -> ThermalDecision {
        let batteryInfo = battery.levelPercent >= 0
            ? "Battery \(battery.levelPercent)% (\(battery.chargingLabel))"
            : battery.chargingLabel

        if isCoolDown {
            return ThermalDecision(
                targetLevel: level,
                title: level == .normal ? "Thermal Normal — Cooled Down" : "Thermal Dropped to \(level.title)",
                body: "iPhone state is now \(level.title) (\(rawState.displayLabel)). \(batteryInfo).",
                isCoolDownAlert: true,
                isChargingCapAlert: false
            )
        }

        switch level {
        case .normal:
            return ThermalDecision(
                targetLevel: .normal,
                title: "Thermal Normal",
                body: "Temperature is normal. \(batteryInfo).",
                isCoolDownAlert: false,
                isChargingCapAlert: false
            )
        case .warm:
            let tip = battery.isCharging
                ? "Unplugging charger while gaming protects battery health."
                : "Lowering screen brightness or FPS helps prevent thermal throttling."
            return ThermalDecision(
                targetLevel: .warm,
                title: "Thermal Warning: Warm",
                body: "iPhone is warming up (\(rawState.displayLabel)). \(batteryInfo). \(tip)",
                isCoolDownAlert: false,
                isChargingCapAlert: false
            )
        case .critical:
            let tip = battery.isCharging
                ? "Unplug your charger and pause gaming immediately to protect battery health."
                : "Pause gaming and let your iPhone cool down to prevent throttling and battery wear."
            return ThermalDecision(
                targetLevel: .critical,
                title: "Thermal Alert: Critical",
                body: "High heat detected (\(rawState.displayLabel)). \(batteryInfo). \(tip)",
                isCoolDownAlert: false,
                isChargingCapAlert: false
            )
        }
    }
}
