import Foundation

/// Rough distance from Bluetooth signal strength. Thresholds are starting values to tune on device.
enum DistanceLabel: String {
    case veryClose = "Very close"
    case nearby = "Nearby"
    case inRange = "In range"

    init(smoothedRSSI: Double) {
        if smoothedRSSI > -60 {
            self = .veryClose
        } else if smoothedRSSI >= -80 {
            self = .nearby
        } else {
            self = .inRange
        }
    }
}

/// Average of the last five RSSI readings.
struct RSSISmoother {
    static let window = 5
    private(set) var samples: [Int] = []

    mutating func add(_ rssi: Int) {
        samples.append(rssi)
        if samples.count > RSSISmoother.window {
            samples.removeFirst(samples.count - RSSISmoother.window)
        }
    }

    var latest: Int? { samples.last }

    var average: Double? {
        guard !samples.isEmpty else { return nil }
        return Double(samples.reduce(0, +)) / Double(samples.count)
    }
}

/// One row in the Nearby list. Memory only.
struct NearbyPerson: Identifiable, Equatable {
    /// Stable for as long as the row exists (the Bluetooth peripheral identifier).
    /// The rotating ID changes underneath it without creating a new row.
    let id: UUID
    var rotatingID: Data
    /// Session public key: what messages to and from this person are sealed with.
    var publicKey: Data
    var firstName: String
    var gender: Gender
    /// Used for filtering only. Never shown.
    var interestedIn: Set<Gender>
    var rssi: Double
    var lastSeen: Date

    var distanceLabel: DistanceLabel { DistanceLabel(smoothedRSSI: rssi) }
}

struct Wave: Equatable {
    enum Direction { case sent, received }
    enum State { case pending, accepted, declined }

    static let timeout: TimeInterval = 120

    let peerID: UUID
    let direction: Direction
    var state: State
    let createdAt: Date

    func isExpired(at date: Date) -> Bool {
        date.timeIntervalSince(createdAt) >= Wave.timeout
    }
}
