import Foundation
import NearbyInteraction
import simd

/// Distance thresholds (metres) that trigger a haptic tick when crossed on the way in.
enum ProximityTicks {
    static let thresholds: [Float] = [3, 1, 0.3]

    static func crossed(from previous: Float?, to current: Float) -> Bool {
        guard let previous else { return false }
        return thresholds.contains { previous >= $0 && current < $0 }
    }
}

/// Wraps one Nearby Interaction session. Main thread only.
final class FindingService: NSObject, ObservableObject {
    enum Mode: Equatable {
        case idle
        /// Waiting for the other phone's discovery token.
        case waitingForPeer
        case ranging
        /// One of the phones has no UWB: show the Bluetooth distance label only.
        case bluetoothOnly
    }

    @Published private(set) var mode: Mode = .idle
    /// Metres.
    @Published private(set) var distance: Float?
    /// Radians, positive to the right. Nil when the peer is outside the direction cone.
    @Published private(set) var horizontalAngle: Float?
    @Published private(set) var stateText = "Idle"
    /// True while the camera is helping to work out direction.
    @Published private(set) var usingCamera = false
    /// Goes up by one each time the distance drops below 3 m, 1 m or 0.3 m. Drives the haptic tick.
    @Published private(set) var tickCount = 0

    /// Called when the session ends for a reason other than `stop()`.
    var onEnded: ((String) -> Void)?
    /// Debug switch: use the camera even on a phone that can measure direction without it.
    var cameraAssistance = false

    /// Newer iPhones cannot measure direction to another phone from the radio
    /// alone; they work it out from distance changes plus camera motion tracking.
    static var needsCameraForDirection: Bool {
        let capabilities = NISession.deviceCapabilities
        return !capabilities.supportsDirectionMeasurement && capabilities.supportsCameraAssistance
    }

    private var session: NISession?
    private var configuration: NINearbyPeerConfiguration?
    private var simulationTimer: Timer?

    static var supportsUWB: Bool {
        NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
    }

    /// Starts a session and returns this phone's archived discovery token to
    /// send to the peer, or nil if this phone cannot do UWB ranging.
    func start() -> Data? {
        stop()
        guard FindingService.supportsUWB else {
            mode = .bluetoothOnly
            stateText = "UWB not supported on this device"
            debugLog("Finding: \(stateText)")
            return nil
        }
        let session = NISession()
        session.delegate = self
        session.delegateQueue = .main
        self.session = session

        guard let token = session.discoveryToken,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
        else {
            session.invalidate()
            self.session = nil
            mode = .bluetoothOnly
            stateText = "No discovery token available"
            debugLog("Finding: \(stateText)")
            return nil
        }
        mode = .waitingForPeer
        stateText = "Waiting for peer token"
        return data
    }

    /// Call with the peer's `uwbToken` payload. Nil means the peer has no UWB.
    func receivePeerToken(_ data: Data?) {
        // Only the first token counts; a later one cannot redirect a running session.
        guard let session, mode == .waitingForPeer else { return }
        guard let data,
              let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data)
        else {
            session.invalidate()
            self.session = nil
            mode = .bluetoothOnly
            stateText = "Peer has no UWB"
            debugLog("Finding: \(stateText)")
            return
        }
        let configuration = NINearbyPeerConfiguration(peerToken: token)
        let forced = cameraAssistance && NISession.deviceCapabilities.supportsCameraAssistance
        if forced || FindingService.needsCameraForDirection {
            configuration.isCameraAssistanceEnabled = true
        }
        usingCamera = configuration.isCameraAssistanceEnabled
        self.configuration = configuration
        session.run(configuration)
        mode = .ranging
        stateText = "Ranging" + (configuration.isCameraAssistanceEnabled ? " (camera assistance)" : "")
        debugLog("Finding: \(stateText)")
    }

    func stop() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        session?.delegate = nil
        session?.invalidate()
        session = nil
        configuration = nil
        distance = nil
        horizontalAngle = nil
        usingCamera = false
        mode = .idle
        stateText = "Idle"
    }

    /// Demo mode: fake a person walking toward the phone.
    func startSimulated() {
        stop()
        mode = .ranging
        stateText = "Simulated"
        distance = 6
        horizontalAngle = 0.6
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, let current = self.distance else { return }
            let next = max(0.2, current - 0.06)
            self.update(distance: next, angle: 0.6 * sin(next * 1.5))
        }
    }

    private func update(distance newDistance: Float?, angle: Float?) {
        if let newDistance {
            if ProximityTicks.crossed(from: distance, to: newDistance) {
                tickCount += 1
            }
            distance = newDistance
        }
        horizontalAngle = angle
    }
}

extension FindingService: NISessionDelegate {
    func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard session === self.session, let object = nearbyObjects.first else { return }
        var angle: Float?
        if let horizontal = object.horizontalAngle {
            angle = horizontal
        } else if let direction = object.direction {
            angle = atan2(direction.x, -direction.z)
        }
        update(distance: object.distance, angle: angle)
    }

    func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject], reason: NINearbyObject.RemovalReason) {
        guard session === self.session else { return }
        switch reason {
        case .peerEnded:
            debugLog("Finding: peer ended the session")
            onEnded?("The other person ended the session.")
        case .timeout:
            // The peer went out of range or was briefly unavailable; keep trying.
            debugLog("Finding: peer timed out, restarting ranging")
            distance = nil
            horizontalAngle = nil
            if let configuration {
                session.run(configuration)
            }
        @unknown default:
            break
        }
    }

    func sessionWasSuspended(_ session: NISession) {
        guard session === self.session else { return }
        stateText = "Suspended"
        debugLog("Finding: session suspended")
    }

    func sessionSuspensionEnded(_ session: NISession) {
        guard session === self.session, let configuration else { return }
        session.run(configuration)
        stateText = "Ranging"
        debugLog("Finding: suspension ended, ranging again")
    }

    func session(_ session: NISession, didInvalidateWith error: Error) {
        guard session === self.session else { return }
        debugLog("Finding: session invalidated: \(error.localizedDescription)")
        if let niError = error as? NIError, niError.code == .userDidNotAllow {
            onEnded?("Nearby Interaction is not allowed. Allow it in Settings, MeetCute.")
        } else {
            onEnded?("The finding session stopped.")
        }
    }
}
