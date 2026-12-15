import ActivityKit
import Foundation

struct ThermalActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var tierRaw: String
        var tierTitle: String
        var rawStateLabel: String
        var batteryPercent: Int
        var isCharging: Bool
        var updatedAt: Date
    }

    var sessionStartedAt: Date
}
