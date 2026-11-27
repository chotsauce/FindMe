import SwiftUI

enum DistanceFormat {
    /// Feet where the locale uses US units, metres everywhere else.
    static func text(metres: Float, usesFeet: Bool) -> String {
        if usesFeet {
            let feet = metres * 3.28084
            return feet < 10 ? String(format: "%.1f ft", feet) : String(format: "%.0f ft", feet)
        }
        return metres < 10 ? String(format: "%.1f m", metres) : String(format: "%.0f m", metres)
    }

    static var localeUsesFeet: Bool {
        Locale.current.measurementSystem == .us
    }
}

struct FindingView: View {
    @EnvironmentObject private var model: AppModel
    let context: FindingContext
    @ObservedObject var finder: FindingService

    var body: some View {
        VStack(spacing: 24) {
            Text("Finding \(context.firstName)")
                .font(.title2.weight(.semibold))
                .padding(.top, 32)

            Spacer()

            switch finder.mode {
            case .bluetoothOnly:
                Text(model.person(context.peerID)?.distanceLabel.rawValue ?? "Out of range")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                Text("Precise finding is not available on one of the phones, so this is a rough Bluetooth estimate.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .idle, .waitingForPeer:
                ProgressView()
                Text("Connecting…")
                    .foregroundStyle(.secondary)
            case .ranging:
                if let angle = finder.horizontalAngle {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 120, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                        .rotationEffect(.radians(Double(angle)))
                        .animation(.easeOut(duration: 0.15), value: angle)
                        .accessibilityLabel("Direction arrow")
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 120, weight: .bold))
                        .foregroundStyle(.quaternary)
                        .accessibilityHidden(true)
                }

                if let distance = finder.distance {
                    Text(DistanceFormat.text(metres: distance, usesFeet: DistanceFormat.localeUsesFeet))
                        .font(.system(size: 72, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                } else {
                    Text("Searching…")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                if finder.horizontalAngle == nil {
                    Text("Hold your phone upright and move it slowly")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            Spacer()

            Button(role: .destructive) {
                model.endFinding()
            } label: {
                Text("End")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .sensoryFeedback(.impact(weight: .light), trigger: finder.tickCount)
    }
}
