import Foundation

/// Keeps the last 50 log lines for the debug panel. Main thread only.
final class DebugLog: ObservableObject {
    static let shared = DebugLog()
    static let maxLines = 50

    @Published private(set) var lines: [String] = []

    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func add(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)"
        print("[MeetCute] \(line)")
        lines.append(line)
        if lines.count > DebugLog.maxLines {
            lines.removeFirst(lines.count - DebugLog.maxLines)
        }
    }

    func clear() {
        lines.removeAll()
    }
}

func debugLog(_ message: String) {
    DebugLog.shared.add(message)
}
