import SwiftUI

struct ThermalGaugeView: View {
    let level: AppThermalLevel
    let rawStateLabel: String
    let isCharging: Bool

    @State private var pulse = false

    private var accentColor: Color {
        switch level {
        case .normal: return .green
        case .warm: return .orange
        case .critical: return .red
        }
    }

    private var symbolName: String {
        switch level {
        case .normal: return "checkmark.shield.fill"
        case .warm: return "thermometer.medium"
        case .critical: return "flame.fill"
        }
    }

    // 260-degree arc = 0.722 of full circle, starting at 140 degrees
    private let arcSpan: Double = 0.722

    var body: some View {
        ZStack {
            // Soft radial ambient glow behind gauge
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accentColor.opacity(pulse ? 0.24 : 0.12), .clear],
                        center: .center,
                        startRadius: 20,
                        endRadius: 120
                    )
                )
                .frame(width: 230, height: 230)

            // Background track
            Circle()
                .trim(from: 0, to: arcSpan)
                .stroke(
                    Color.primary.opacity(0.08),
                    style: StrokeStyle(lineWidth: 16, lineCap: .round)
                )
                .rotationEffect(.degrees(140))
                .frame(width: 184, height: 184)

            // Active gradient arc
            Circle()
                .trim(from: 0, to: arcSpan * level.gaugeProgress)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [.green, .yellow, .orange, .red]),
                        center: .center,
                        startAngle: .degrees(140),
                        endAngle: .degrees(400)
                    ),
                    style: StrokeStyle(lineWidth: 16, lineCap: .round)
                )
                .rotationEffect(.degrees(140))
                .frame(width: 184, height: 184)
                .shadow(color: accentColor.opacity(0.35), radius: 8, x: 0, y: 2)
                .animation(.spring(response: 0.65, dampingFraction: 0.78), value: level)

            // Center Readout
            VStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .scaleEffect(level >= .warm && pulse ? 1.08 : 1.0)

                Text(level.title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                HStack(spacing: 4) {
                    Text("iOS \(rawStateLabel)")
                    if isCharging {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
