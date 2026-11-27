import SwiftUI

struct DebugPanelView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var bluetooth: BluetoothService
    @ObservedObject var finder: FindingService
    @ObservedObject private var log = DebugLog.shared

    var body: some View {
        Form {
            Section("Switches") {
                Toggle("60-second ID rotation", isOn: $model.shortRotation)
                Toggle("2-minute toggle timer", isOn: $model.shortTimer)
                Toggle("Force camera assistance for direction", isOn: $model.cameraAssistance)
                Toggle("Demo mode (fake people, no Bluetooth)", isOn: $model.demoMode)
                Text("The timer, camera and demo switches apply the next time the toggle is turned on or a finding session starts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Bluetooth") {
                LabeledContent("State", value: bluetooth.stateText)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    LabeledContent("Rotating ID", value: model.currentRotatingID?.hexString ?? "none (toggle off)")
                    LabeledContent("Next rotation", value: model.isOpen ? "\(model.secondsToNextRotation) s" : "n/a")
                }
            }

            Section("Peers (raw / smoothed RSSI)") {
                if bluetooth.debugPeers.isEmpty {
                    Text("None")
                        .foregroundStyle(.secondary)
                }
                ForEach(bluetooth.debugPeers) { peer in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(peer.rotatingID.map { String($0.hexString.prefix(16)) } ?? "ID not read yet")
                        Text(DebugPanelView.signalText(peer) + " · " + peer.connection)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Nearby Interaction") {
                LabeledContent("UWB supported", value: FindingService.supportsUWB ? "yes" : "no")
                LabeledContent("Direction needs camera", value: FindingService.needsCameraForDirection ? "yes" : "no")
                LabeledContent("State", value: finder.stateText)
            }

            Section("Log (last \(DebugLog.maxLines) lines)") {
                if log.lines.isEmpty {
                    Text("Empty")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(log.lines.enumerated().reversed()), id: \.offset) { item in
                    Text(item.element)
                }
                if !log.lines.isEmpty {
                    ShareLink("Share log", item: log.lines.joined(separator: "\n"))
                }
            }
        }
        .font(.system(.footnote, design: .monospaced))
        .navigationTitle("Debug")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func signalText(_ peer: PeerDebugInfo) -> String {
        let raw = peer.rawRSSI.map { "\($0)" } ?? "?"
        let smoothed = peer.smoothedRSSI.map { String(format: "%.1f", $0) } ?? "?"
        return "\(raw) / \(smoothed) dBm"
    }
}
