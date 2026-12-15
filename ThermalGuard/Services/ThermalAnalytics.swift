import Foundation

enum ThermalAnalytics {
    /// Computes session thermal distribution and an estimated battery heat-wear risk score.
    static func summarize(samples: [ThermalSamplePoint]) -> ThermalSessionSummary {
        guard !samples.isEmpty else {
            return ThermalSessionSummary(
                totalSamples: 0,
                normalRatio: 1.0,
                warmRatio: 0.0,
                criticalRatio: 0.0,
                peakLevel: .normal,
                warmWhileChargingCount: 0,
                batteryHealthImpactLabel: "Optimal",
                batteryHealthImpactScore: 0
            )
        }

        let total = Double(samples.count)
        let normalCount = samples.filter { $0.level == .normal }.count
        let warmCount = samples.filter { $0.level == .warm }.count
        let criticalCount = samples.filter { $0.level == .critical }.count
        let warmChargingCount = samples.filter { $0.level >= .warm && $0.isCharging }.count
        let peak = samples.map(\.level).max() ?? .normal

        let normalRatio = Double(normalCount) / total
        let warmRatio = Double(warmCount) / total
        let criticalRatio = Double(criticalCount) / total
        let warmChargingRatio = Double(warmChargingCount) / total

        // Weighted heat-wear score: critical weighs 2.5x warm, charging while hot adds penalty.
        let rawScore = (warmRatio * 45.0) + (criticalRatio * 95.0) + (warmChargingRatio * 30.0)
        let clampedScore = min(100, max(0, Int(rawScore.rounded())))

        let label: String
        switch clampedScore {
        case 0..<20: label = "Optimal"
        case 20..<50: label = "Moderate"
        default: label = "High Stress"
        }

        return ThermalSessionSummary(
            totalSamples: samples.count,
            normalRatio: normalRatio,
            warmRatio: warmRatio,
            criticalRatio: criticalRatio,
            peakLevel: peak,
            warmWhileChargingCount: warmChargingCount,
            batteryHealthImpactLabel: label,
            batteryHealthImpactScore: clampedScore
        )
    }

    /// Downsamples timeline points when history grows beyond maxPoints while keeping latest samples.
    static func trimAndCompress(
        samples: [ThermalSamplePoint],
        maxPoints: Int = 240
    ) -> [ThermalSamplePoint] {
        guard samples.count > maxPoints else { return samples }
        return Array(samples.suffix(maxPoints))
    }
}
