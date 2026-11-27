import Foundation
import SwiftUI

struct FindingContext: Equatable {
    let peerID: UUID
    let firstName: String
}

/// Toggle state, timer, Nearby list and wave state. Main thread only.
final class AppModel: ObservableObject {
    static let standardDuration: TimeInterval = 2 * 60 * 60
    static let debugDuration: TimeInterval = 2 * 60

    @Published private(set) var profile: Profile?
    @Published private(set) var isOpen = false
    @Published private(set) var expiresAt: Date?
    @Published private(set) var people: [NearbyPerson] = []
    @Published private(set) var waves: [UUID: Wave] = [:]
    @Published private(set) var finding: FindingContext?
    @Published private(set) var bluetoothProblem: String?
    /// One-line message shown on Home (for example why a finding session ended).
    @Published var notice: String?

    // Debug switches, kept across launches.
    @Published var shortRotation: Bool { didSet { defaults.set(shortRotation, forKey: Keys.shortRotation) } }
    @Published var shortTimer: Bool { didSet { defaults.set(shortTimer, forKey: Keys.shortTimer) } }
    @Published var cameraAssistance: Bool { didSet { defaults.set(cameraAssistance, forKey: Keys.cameraAssistance) } }
    @Published var demoMode: Bool { didSet { defaults.set(demoMode, forKey: Keys.demoMode) } }

    let bluetooth = BluetoothService()
    let finder = FindingService()

    private enum Keys {
        static let shortRotation = "debug.shortRotation"
        static let shortTimer = "debug.shortTimer"
        static let cameraAssistance = "debug.cameraAssistance"
        static let demoMode = "debug.demoMode"
    }

    /// Set by the `-screenshot <scene>` launch argument. Puts the app straight into
    /// one screen with demo data so the simulator can capture it. Nothing is saved.
    let screenshotScene: String?

    private let defaults: UserDefaults
    private var session: Session?
    private var sessionIsDemo = false
    private var lastWindow: UInt64?
    private var timer: Timer?
    private var unresolved: [(message: HandshakeMessage, receivedAt: Date)] = []
    private var lastForcedRefresh = Date.distantPast
    private lazy var resolver: ProfileResolver = LocalResolver(
        profileData: { [weak self] id in self?.bluetooth.cachedProfileData(for: id) },
        me: { [weak self] in self?.profile }
    )

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortRotation = defaults.bool(forKey: Keys.shortRotation)
        shortTimer = defaults.bool(forKey: Keys.shortTimer)
        cameraAssistance = defaults.bool(forKey: Keys.cameraAssistance)
        #if targetEnvironment(simulator)
        // The Simulator has no Bluetooth, so default to fake people there.
        demoMode = defaults.object(forKey: Keys.demoMode) as? Bool ?? true
        #else
        demoMode = defaults.bool(forKey: Keys.demoMode)
        #endif
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-screenshot"), flag + 1 < arguments.count {
            screenshotScene = arguments[flag + 1]
            demoMode = true
            profile = screenshotScene == "onboarding"
                ? nil : Profile(firstName: "Alex", gender: .woman, interestedIn: [.man, .nonbinary])
        } else {
            screenshotScene = nil
            profile = ProfileStore.load(from: defaults)
        }

        bluetooth.currentID = { [weak self] in self?.currentRotatingID }
        bluetooth.profilePayload = { [weak self] in
            guard let profile = self?.profile else { return nil }
            return try? JSONEncoder().encode(profile)
        }
        bluetooth.onEvent = { [weak self] event in self?.handle(event) }
        finder.onEnded = { [weak self] reason in
            self?.endFinding(notifyPeer: true, notice: reason)
        }
    }

    // MARK: - Profile

    func saveProfile(_ newProfile: Profile) {
        guard let clean = newProfile.sanitized() else { return }
        let changed = clean != profile
        profile = clean
        ProfileStore.save(clean, to: defaults)
        // A changed profile changes who is compatible, so start a fresh session.
        if changed, isOpen {
            setOpen(false)
            notice = "Profile changed. Turn the toggle on again when you are ready."
        }
    }

    func resetEverything() {
        setOpen(false)
        ProfileStore.clear(from: defaults)
        profile = nil
        shortRotation = false
        shortTimer = false
        cameraAssistance = false
        #if !targetEnvironment(simulator)
        demoMode = false
        #endif
        notice = nil
        DebugLog.shared.clear()
    }

    // MARK: - Toggle

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        if open {
            guard profile != nil else { return }
            let duration = shortTimer ? AppModel.debugDuration : AppModel.standardDuration
            let newSession = Session(duration: duration)
            session = newSession
            sessionIsDemo = demoMode
            expiresAt = newSession.expiresAt
            lastWindow = currentWindow
            isOpen = true
            notice = nil
            debugLog("Toggle on for \(Int(duration / 60)) min" + (sessionIsDemo ? " (demo mode)" : ""))

            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
            if sessionIsDemo {
                startDemo()
            } else {
                bluetooth.start()
            }
        } else {
            if finding != nil {
                endFinding(notifyPeer: true, notice: nil)
            }
            timer?.invalidate()
            timer = nil
            bluetooth.stop()
            // Erase the key: the rotating IDs of this session can never be produced again.
            session = nil
            expiresAt = nil
            lastWindow = nil
            people = []
            waves = [:]
            unresolved = []
            isOpen = false
            debugLog("Toggle off")
        }
    }

    private func tick() {
        let now = Date()
        guard let session else { return }

        if now >= session.expiresAt {
            debugLog("Timer expired")
            setOpen(false)
            notice = "Your toggle turned itself off."
            return
        }

        let window = currentWindow
        if window != lastWindow {
            lastWindow = window
            debugLog("Rotating ID changed to \(currentRotatingID?.hexString.prefix(8) ?? "")")
            bluetooth.refreshAll()
        }

        for (id, wave) in waves where wave.isExpired(at: now) {
            expireWave(id)
        }
        unresolved.removeAll { now.timeIntervalSince($0.receivedAt) > 15 }
    }

    func appMovedToBackground() {
        // Phone-to-phone UWB ranging stops in the background, so end cleanly.
        if finding != nil {
            endFinding(notifyPeer: true, notice: "Finding ended because the app went to the background.")
        }
    }

    // MARK: - Rotating ID

    var rotationWindow: TimeInterval {
        shortRotation ? RotatingID.debugWindow : RotatingID.standardWindow
    }

    private var currentWindow: UInt64 {
        RotatingID.windowNumber(at: Date(), windowLength: rotationWindow)
    }

    var currentRotatingID: Data? {
        guard let session else { return nil }
        return RotatingID.id(key: session.key, window: currentWindow)
    }

    var secondsToNextRotation: Int {
        RotatingID.secondsUntilNextWindow(at: Date(), windowLength: rotationWindow)
    }

    // MARK: - Waves

    func person(_ id: UUID) -> NearbyPerson? {
        people.first { $0.id == id }
    }

    /// The received wave to show right now. Held back during a finding session.
    var incomingWaver: NearbyPerson? {
        guard finding == nil else { return nil }
        return waves.values
            .filter { $0.direction == .received && $0.state == .pending }
            .sorted { $0.createdAt < $1.createdAt }
            .compactMap { person($0.peerID) }
            .first
    }

    func sendWave(to id: UUID) {
        guard isOpen, finding == nil, person(id) != nil else { return }
        if let existing = waves[id] {
            guard existing.direction == .received else { return }
            if existing.state == .pending {
                waveBack(to: id)
                return
            }
            // We said "Not now" earlier and changed our mind: send our own wave.
        }
        waves[id] = Wave(peerID: id, direction: .sent, state: .pending, createdAt: Date())
        debugLog("Waved at \(person(id)?.firstName ?? "?")")
        if sessionIsDemo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.receive(type: .waveBack, token: nil, from: id)
            }
            return
        }
        bluetooth.setKeepOpen(true, for: id)
        send(.wave, to: id)
    }

    func waveBack(to id: UUID) {
        guard isOpen, finding == nil, let wave = waves[id],
              wave.direction == .received, wave.state == .pending, person(id) != nil
        else { return }
        debugLog("Waved back at \(person(id)?.firstName ?? "?")")
        send(.waveBack, to: id)
        startFinding(with: id)
    }

    /// Silent to the sender's user: their screen does not change.
    func decline(_ id: UUID) {
        guard var wave = waves[id], wave.direction == .received, wave.state == .pending else { return }
        wave.state = .declined
        waves[id] = wave
        send(.decline, to: id)
    }

    private func expireWave(_ id: UUID) {
        guard waves.removeValue(forKey: id) != nil else { return }
        if finding?.peerID != id {
            bluetooth.setKeepOpen(false, for: id)
        }
    }

    private func send(_ type: HandshakeMessage.Kind, to id: UUID, token: Data? = nil) {
        guard !sessionIsDemo, let from = currentRotatingID else { return }
        bluetooth.send(HandshakeMessage(type: type, from: from, token: token), to: id)
    }

    // MARK: - Finding

    private func startFinding(with id: UUID) {
        guard finding == nil, let person = person(id) else { return }
        waves[id] = nil
        finding = FindingContext(peerID: id, firstName: person.firstName)
        debugLog("Finding started with \(person.firstName)")

        if sessionIsDemo {
            finder.startSimulated()
            return
        }
        bluetooth.setKeepOpen(true, for: id)
        finder.cameraAssistance = cameraAssistance
        let token = finder.start()
        send(.uwbToken, to: id, token: token)
    }

    func endFinding(notifyPeer: Bool = true, notice newNotice: String? = nil) {
        guard let context = finding else { return }
        if notifyPeer {
            send(.end, to: context.peerID)
        }
        finder.stop()
        finding = nil
        bluetooth.setKeepOpen(false, for: context.peerID)
        if let newNotice {
            notice = newNotice
        }
        debugLog("Finding ended")
    }

    // MARK: - Bluetooth events

    private func handle(_ event: BluetoothEvent) {
        switch event {
        case .peerRead(let handle):
            resolve(handle)
        case .peerSignal(let id, let rssi):
            guard let index = people.firstIndex(where: { $0.id == id }) else { return }
            people[index].rssi = rssi
            people[index].lastSeen = Date()
        case .peerLost(let id):
            removePerson(id, notice: "Lost contact with the other phone.")
        case .message(let message):
            receive(message)
        case .sendFailed(let id, let type):
            if type == .wave {
                // Let the user try again instead of waiting out a wave that never arrived.
                expireWave(id)
            }
        case .stateChanged:
            bluetoothProblem = bluetooth.problemText
        }
    }

    private func resolve(_ handle: PeerHandle) {
        let resolver = self.resolver
        Task { @MainActor [weak self] in
            let profile = try? await resolver.resolve(peer: handle)
            self?.apply(profile, for: handle)
        }
    }

    private func apply(_ profile: Profile?, for handle: PeerHandle) {
        guard isOpen, !sessionIsDemo else { return }
        guard let profile else {
            // Fails the filter (or no longer passes it): never in the list.
            removePerson(handle.peripheralID, notice: nil)
            return
        }

        // iOS can hand the same phone a new peripheral identifier. Same rotating
        // ID means same person, so move the row instead of adding a second one.
        if let old = people.first(where: { $0.rotatingID == handle.rotatingID && $0.id != handle.peripheralID }) {
            people.removeAll { $0.id == old.id }
            if waves[old.id] != nil { waves[old.id] = nil }
            if finding?.peerID == old.id {
                endFinding(notifyPeer: false, notice: "Lost contact with the other phone.")
            }
            bluetooth.forget(old.id)
        }

        let rssi = bluetooth.smoothedRSSI(for: handle.peripheralID) ?? -70
        if let index = people.firstIndex(where: { $0.id == handle.peripheralID }) {
            people[index].rotatingID = handle.rotatingID
            people[index].firstName = profile.firstName
            people[index].gender = profile.gender
            people[index].interestedIn = profile.interestedIn
            people[index].lastSeen = Date()
        } else {
            people.append(NearbyPerson(
                id: handle.peripheralID,
                rotatingID: handle.rotatingID,
                firstName: profile.firstName,
                gender: profile.gender,
                interestedIn: profile.interestedIn,
                rssi: rssi,
                lastSeen: Date()
            ))
            debugLog("\(profile.firstName) is nearby")
        }

        // Messages that arrived before we knew this ID can be handled now.
        let waiting = unresolved
        unresolved = []
        for item in waiting {
            receive(item.message, receivedAt: item.receivedAt)
        }
    }

    private func removePerson(_ id: UUID, notice newNotice: String?) {
        if finding?.peerID == id {
            endFinding(notifyPeer: false, notice: newNotice)
        }
        waves[id] = nil
        people.removeAll { $0.id == id }
    }

    private func receive(_ message: HandshakeMessage, receivedAt: Date = Date()) {
        guard isOpen else { return }
        guard let sender = people.first(where: { $0.rotatingID == message.from }) else {
            // Unknown ID: the sender may have just rotated or restarted its session.
            // Re-read everyone's ID and try again when the reads come back.
            unresolved.append((message, receivedAt))
            if Date().timeIntervalSince(lastForcedRefresh) > 5 {
                lastForcedRefresh = Date()
                bluetooth.refreshAll()
            }
            return
        }
        receive(type: message.type, token: message.token, from: sender.id)
    }

    private func receive(type: HandshakeMessage.Kind, token: Data?, from id: UUID) {
        guard isOpen, let sender = person(id) else { return }
        debugLog("Received \(type.rawValue) from \(sender.firstName)")

        switch type {
        case .wave:
            if finding?.peerID == id { return }
            if let existing = waves[id] {
                if existing.direction == .sent, finding == nil {
                    // We waved at them too: that is mutual, so answer and start.
                    send(.waveBack, to: id)
                    startFinding(with: id)
                }
                // A repeat of a wave we already hold (or declined) changes nothing.
                return
            }
            waves[id] = Wave(peerID: id, direction: .received, state: .pending, createdAt: Date())

        case .waveBack:
            guard finding == nil, let wave = waves[id],
                  wave.direction == .sent, wave.state == .pending
            else { return }
            startFinding(with: id)

        case .decline:
            // Remember it, show nothing. The row keeps saying "Waved" until the timeout.
            guard var wave = waves[id], wave.direction == .sent, wave.state == .pending else { return }
            wave.state = .declined
            waves[id] = wave
            bluetooth.setKeepOpen(false, for: id)

        case .uwbToken:
            guard finding?.peerID == id else { return }
            finder.receivePeerToken(token)

        case .end:
            guard finding?.peerID == id else { return }
            endFinding(notifyPeer: false, notice: "\(sender.firstName) ended the session.")
        }
    }

    // MARK: - Demo mode

    /// Called by Home once it is on screen when a screenshot scene was requested.
    func enterScreenshotScene() {
        guard let scene = screenshotScene, scene != "onboarding", scene != "home-off" else { return }
        setOpen(true)
        if scene == "finding", let first = people.first {
            startFinding(with: first.id)
        }
    }

    private func startDemo() {
        guard let me = profile else { return }
        let names: [Gender: [String]] = [
            .woman: ["Maya", "Elena"],
            .man: ["Sam", "Theo"],
            .nonbinary: ["Riley", "Quinn"],
        ]
        var fakes: [NearbyPerson] = []
        let signal: [Double] = [-52, -71, -86]
        for gender in Gender.allCases where me.interestedIn.contains(gender) {
            for name in names[gender] ?? [] where fakes.count < 3 {
                fakes.append(NearbyPerson(
                    id: UUID(),
                    rotatingID: Data((0..<RotatingID.length).map { _ in UInt8.random(in: 0...255) }),
                    firstName: name,
                    gender: gender,
                    interestedIn: [me.gender],
                    rssi: signal[fakes.count],
                    lastSeen: Date()
                ))
            }
        }
        people = fakes

        // One fake person waves after a few seconds so the incoming prompt can be seen.
        if let waver = fakes.last, screenshotScene == nil || screenshotScene == "wave" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self, self.sessionIsDemo else { return }
                self.receive(type: .wave, token: nil, from: waver.id)
            }
        }
    }
}
