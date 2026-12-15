import XCTest
@testable import ThermalGuard

final class ThermalStateEngineTests: XCTestCase {
    private let unpluggedBattery = BatterySnapshot(levelPercent: 62, isCharging: false, isFull: false)
    private let chargingBattery = BatterySnapshot(levelPercent: 72, isCharging: true, isFull: false)

    func testThermalStateMappingWithSeriousAsCritical() {
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.nominal, treatSeriousAsCritical: true), .normal)
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.fair, treatSeriousAsCritical: true), .warm)
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.serious, treatSeriousAsCritical: true), .critical)
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.critical, treatSeriousAsCritical: true), .critical)
    }

    func testThermalStateMappingWithSeriousAsWarm() {
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.serious, treatSeriousAsCritical: false), .warm)
        XCTAssertEqual(ThermalStateEngine.mapThermalLevel(.critical, treatSeriousAsCritical: false), .critical)
    }

    func testInitialNormalStateDoesNotNotify() {
        var engine = ThermalStateEngine()
        let decision = engine.evaluate(
            rawState: .nominal,
            battery: unpluggedBattery,
            preferences: ThermalPreferences(),
            now: Date(timeIntervalSince1970: 1000)
        )
        XCTAssertNil(decision)
        XCTAssertEqual(engine.currentLevel, .normal)
    }

    func testInitialWarmStateNotifiesImmediately() {
        var engine = ThermalStateEngine()
        let decision = engine.evaluate(
            rawState: .fair,
            battery: chargingBattery,
            preferences: ThermalPreferences(),
            now: Date(timeIntervalSince1970: 1000)
        )
        XCTAssertNotNil(decision)
        XCTAssertEqual(decision?.targetLevel, .warm)
        XCTAssertTrue(decision?.body.contains("Charging") ?? false)
    }

    func testEscalationNormalToWarmToCriticalFiresImmediately() {
        var engine = ThermalStateEngine()
        let prefs = ThermalPreferences(cooldownSeconds: 120, coolDownDebounceSeconds: 30)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertNil(engine.evaluate(rawState: .nominal, battery: chargingBattery, preferences: prefs, now: t0))

        let warmAlert = engine.evaluate(
            rawState: .fair,
            battery: chargingBattery,
            preferences: prefs,
            now: t0.addingTimeInterval(5)
        )
        XCTAssertEqual(warmAlert?.targetLevel, .warm)
        XCTAssertEqual(warmAlert?.isCoolDownAlert, false)

        let criticalAlert = engine.evaluate(
            rawState: .serious,
            battery: chargingBattery,
            preferences: prefs,
            now: t0.addingTimeInterval(10)
        )
        XCTAssertEqual(criticalAlert?.targetLevel, .critical)
        XCTAssertTrue(criticalAlert?.body.contains("Unplug your charger") ?? false)
    }

    func testCoolDownRequiresDebounceAndRespectsCooldownOnRepeatEscalation() {
        var engine = ThermalStateEngine()
        let prefs = ThermalPreferences(cooldownSeconds: 120, coolDownDebounceSeconds: 30, notifyOnCoolDown: true)
        let t0 = Date(timeIntervalSince1970: 1000)

        _ = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0)
        _ = engine.evaluate(rawState: .fair, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(5))

        // First nominal sample starts 30s debounce -> should NOT notify yet
        XCTAssertNil(engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(15)))
        XCTAssertEqual(engine.currentLevel, .warm)

        // After 20s (still < 30s debounce) -> still should NOT notify
        XCTAssertNil(engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(35)))

        // At 30s sustained nominal -> notifies cool-down
        let coolAlert = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(45))
        XCTAssertEqual(coolAlert?.targetLevel, .normal)
        XCTAssertEqual(coolAlert?.isCoolDownAlert, true)
        XCTAssertEqual(engine.currentLevel, .normal)

        // Rapid re-escalation to warm within 120s cooldown is suppressed
        let suppressedWarm = engine.evaluate(rawState: .fair, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(60))
        XCTAssertNil(suppressedWarm)

        // Cool back to nominal for 30s debounce before testing post-cooldown escalation
        _ = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(65))
        _ = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(96))
        XCTAssertEqual(engine.currentLevel, .normal)

        // After cooldown expires (> 120s since t0+5s), warming again notifies
        let allowedWarm = engine.evaluate(rawState: .fair, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(140))
        XCTAssertEqual(allowedWarm?.targetLevel, .warm)
    }

    func testHot80PercentChargingGuardTriggersOnceAndResetsOnUnplug() {
        var engine = ThermalStateEngine()
        let prefs = ThermalPreferences(hotChargingThresholdPercent: 80)
        let t0 = Date(timeIntervalSince1970: 2000)

        let warm79 = BatterySnapshot(levelPercent: 79, isCharging: true, isFull: false)
        let warm81 = BatterySnapshot(levelPercent: 81, isCharging: true, isFull: false)
        let warm82Unplugged = BatterySnapshot(levelPercent: 82, isCharging: false, isFull: false)

        _ = engine.evaluate(rawState: .fair, battery: warm79, preferences: prefs, now: t0)

        let alert1 = engine.evaluate(rawState: .fair, battery: warm81, preferences: prefs, now: t0.addingTimeInterval(10))
        XCTAssertEqual(alert1?.isChargingCapAlert, true)

        XCTAssertNil(engine.evaluate(rawState: .fair, battery: warm81, preferences: prefs, now: t0.addingTimeInterval(20)))

        _ = engine.evaluate(rawState: .fair, battery: warm82Unplugged, preferences: prefs, now: t0.addingTimeInterval(30))
        let alert2 = engine.evaluate(rawState: .fair, battery: warm81, preferences: prefs, now: t0.addingTimeInterval(40))
        XCTAssertEqual(alert2?.isChargingCapAlert, true)
    }

    func testSnoozeSuppressesWarmButAllowsCritical() {
        var engine = ThermalStateEngine()
        let prefs = ThermalPreferences()
        let t0 = Date(timeIntervalSince1970: 3000)

        _ = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0)
        engine.snooze(for: 900, now: t0.addingTimeInterval(5))

        // Warm should be suppressed while snoozed
        let warmDecision = engine.evaluate(rawState: .fair, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(15))
        XCTAssertNil(warmDecision)

        // Critical safety alert MUST still fire even when snoozed
        let criticalDecision = engine.evaluate(rawState: .critical, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(25))
        XCTAssertEqual(criticalDecision?.targetLevel, .critical)
    }

    func testAlertOnlyWhenChargingForWarm() {
        var engine = ThermalStateEngine()
        let prefs = ThermalPreferences(alertOnlyWhenChargingForWarm: true)
        let t0 = Date(timeIntervalSince1970: 4000)

        _ = engine.evaluate(rawState: .nominal, battery: unpluggedBattery, preferences: prefs, now: t0)

        // Unplugged Warm is suppressed
        XCTAssertNil(engine.evaluate(rawState: .fair, battery: unpluggedBattery, preferences: prefs, now: t0.addingTimeInterval(10)))

        // Reset to nominal and escalate while charging -> notifies
        var engine2 = ThermalStateEngine()
        _ = engine2.evaluate(rawState: .nominal, battery: chargingBattery, preferences: prefs, now: t0)
        let decision = engine2.evaluate(rawState: .fair, battery: chargingBattery, preferences: prefs, now: t0.addingTimeInterval(10))
        XCTAssertEqual(decision?.targetLevel, .warm)
    }

    func testThermalAnalyticsHeatWearScoreAndTrim() {
        let samples = [
            ThermalSamplePoint(timestamp: Date(timeIntervalSince1970: 100), rawSeverity: 0, level: .normal, batteryPercent: 70, isCharging: false),
            ThermalSamplePoint(timestamp: Date(timeIntervalSince1970: 120), rawSeverity: 1, level: .warm, batteryPercent: 72, isCharging: true),
            ThermalSamplePoint(timestamp: Date(timeIntervalSince1970: 140), rawSeverity: 2, level: .critical, batteryPercent: 74, isCharging: true)
        ]

        let summary = ThermalAnalytics.summarize(samples: samples)
        XCTAssertEqual(summary.totalSamples, 3)
        XCTAssertEqual(summary.peakLevel, .critical)
        XCTAssertEqual(summary.warmWhileChargingCount, 2)
        XCTAssertGreaterThan(summary.batteryHealthImpactScore, 40)

        let trimmed = ThermalAnalytics.trimAndCompress(samples: samples, maxPoints: 2)
        XCTAssertEqual(trimmed.count, 2)
        XCTAssertEqual(trimmed.first?.level, .warm)
    }
}
