import Foundation
import SwiftUI

enum ExchangeKind {
    case bio, photo, meet
}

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
    /// Set after a mutual wave: the stage where bios, selfies and a meet can be agreed.
    @Published private(set) var connection: Connection?
    @Published private(set) var finding: FindingContext?
    /// The hosted event this phone has joined, if any.
    @Published private(set) var event: Event?
    /// The safety screen is shown before the first meet.
    @Published private(set) var hasSeenSafety: Bool
    /// Shown as an alert (for example when the other person screenshots your selfie).
    @Published var alertMessage: String?
    @Published private(set) var bluetoothProblem: String?
    /// One-line message shown on Home (for example why a finding session ended).
    @Published var notice: String?

    // Debug switches, kept across launches.
    @Published var shortRotation: Bool { didSet { defaults.set(shortRotation, forKey: Keys.shortRotation) } }
    @Published var shortTimer: Bool { didSet { defaults.set(shortTimer, forKey: Keys.shortTimer) } }
    @Published var cameraAssistance: Bool { didSet { defaults.set(cameraAssistance, forKey: Keys.cameraAssistance) } }
    @Published var demoMode: Bool { didSet { defaults.set(demoMode, forKey: Keys.demoMode) } }
    /// The in-app notifications switch. iOS has its own permission on top of this.
    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled)
            if notificationsEnabled {
                notifier.requestPermission()
            }
        }
    }

    let bluetooth = BluetoothService()
    let finder = FindingService()
    let notifier = Notifier()

    private enum Keys {
        static let shortRotation = "debug.shortRotation"
        static let shortTimer = "debug.shortTimer"
        static let cameraAssistance = "debug.cameraAssistance"
        static let demoMode = "debug.demoMode"
        static let notificationsEnabled = "notificationsEnabled"
        static let event = "event"
        static let eventJoinedAt = "eventJoinedAt"
        static let hasSeenSafety = "hasSeenSafety"
        static let termsAccepted = "termsAcceptedVersion"
    }

    /// Set by the `-screenshot <scene>` launch argument. Puts the app straight into
    /// one screen with demo data so the simulator can capture it. Nothing is saved.
    let screenshotScene: String?

    private let defaults: UserDefaults
    private var session: Session?
    private var sessionIsDemo = false
    private var lastWindow: UInt64?
    private var timer: Timer?
    private var unresolved: [(envelope: Data, receivedAt: Date)] = []
    private var sendCounter: UInt64 = 0
    /// Highest message number accepted from each peer public key (replay protection).
    private var lastSequence: [Data: UInt64] = [:]
    private var lastForcedRefresh = Date.distantPast
    private var isForeground = true
    /// Public keys of people blocked in this run of the app.
    private var blocked: Set<Data> = []
    /// A meet was agreed while the app was in the background; finding starts when it is opened.
    private var deferredFindingPeer: UUID?
    private var stashedPeerToken: (received: Bool, token: Data?) = (false, nil)
    private lazy var resolver: ProfileResolver = LocalResolver(
        profileData: { [weak self] id in self?.bluetooth.cachedProfileData(for: id) },
        me: { [weak self] in self?.effectiveProfile }
    )

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortRotation = defaults.bool(forKey: Keys.shortRotation)
        shortTimer = defaults.bool(forKey: Keys.shortTimer)
        cameraAssistance = defaults.bool(forKey: Keys.cameraAssistance)
        notificationsEnabled = defaults.object(forKey: Keys.notificationsEnabled) as? Bool ?? true
        hasSeenSafety = defaults.bool(forKey: Keys.hasSeenSafety)
        #if targetEnvironment(simulator)
        // The Simulator has no Bluetooth, so default to fake people there.
        demoMode = defaults.object(forKey: Keys.demoMode) as? Bool ?? true
        #else
        demoMode = defaults.bool(forKey: Keys.demoMode)
        #endif
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-screenshot"), flag + 1 < arguments.count {
            let scene = arguments[flag + 1]
            screenshotScene = scene
            demoMode = true
            profile = scene.hasPrefix("onboarding")
                ? nil : Profile(firstName: "Alex", gender: .woman, interestedIn: [.man], bio: AppModel.demoBios[0])
        } else {
            screenshotScene = nil
            profile = ProfileStore.load(from: defaults)
        }

        bluetooth.currentID = { [weak self] in
            // A read can wake the app after the timer ran out in the background.
            guard let self, !self.expireIfNeeded(),
                  let id = self.currentRotatingID, let session = self.session
            else { return nil }
            return id + session.publicKey
        }
        bluetooth.profilePayload = { [weak self] in
            guard let self, !self.expireIfNeeded(), let profile = self.effectiveProfile else { return nil }
            // The bio is never part of what nearby phones can read.
            return try? JSONEncoder().encode(profile.publicCopy)
        }
        bluetooth.onEvent = { [weak self] event in self?.handle(event) }
        finder.onEnded = { [weak self] reason in
            self?.endFinding(notifyPeer: true, notice: reason)
        }
        if screenshotScene == nil {
            loadEvent()
        }
    }

    // MARK: - Profile

    func saveProfile(_ newProfile: Profile) {
        guard let clean = newProfile.sanitized() else { return }
        let changed = clean.publicCopy != profile?.publicCopy
        profile = clean
        ProfileStore.save(clean, to: defaults)
        // A changed profile changes who is compatible, so start a fresh session.
        if changed, isOpen {
            setOpen(false)
            notice = "Profile changed. Turn the toggle on again when you are ready."
        }
    }

    /// The profile as other phones see it: in an event, the event decides the purpose.
    var effectiveProfile: Profile? {
        guard var current = profile else { return nil }
        current.purpose = purpose
        return current
    }

    var purpose: Purpose {
        event?.purpose ?? profile?.purpose ?? .dating
    }

    func setPurpose(_ newPurpose: Purpose) {
        guard var current = profile, current.purpose != newPurpose else { return }
        current.purpose = newPurpose
        saveProfile(current)
    }

    /// Recorded when onboarding is completed.
    func acceptTerms() {
        defaults.set(LegalText.version, forKey: Keys.termsAccepted)
    }

    func markSafetySeen() {
        hasSeenSafety = true
        defaults.set(true, forKey: Keys.hasSeenSafety)
    }

    // MARK: - Events

    static let eventLifetime: TimeInterval = 24 * 60 * 60

    func joinEvent(_ newEvent: Event) {
        let wasOpen = isOpen
        setOpen(false)
        event = newEvent
        if let data = try? JSONEncoder().encode(newEvent) {
            defaults.set(data, forKey: Keys.event)
            defaults.set(Date(), forKey: Keys.eventJoinedAt)
        }
        notice = wasOpen ? "Joined \(newEvent.name). Turn the toggle on again when you are ready." : nil
        debugLog("Joined event \(newEvent.code)")
    }

    func leaveEvent() {
        guard event != nil else { return }
        setOpen(false)
        event = nil
        defaults.removeObject(forKey: Keys.event)
        defaults.removeObject(forKey: Keys.eventJoinedAt)
        notice = nil
        debugLog("Left event")
    }

    private func loadEvent() {
        guard let data = defaults.data(forKey: Keys.event),
              let saved = try? JSONDecoder().decode(Event.self, from: data),
              let joinedAt = defaults.object(forKey: Keys.eventJoinedAt) as? Date,
              Date().timeIntervalSince(joinedAt) < AppModel.eventLifetime
        else {
            defaults.removeObject(forKey: Keys.event)
            defaults.removeObject(forKey: Keys.eventJoinedAt)
            return
        }
        event = saved
    }

    func resetEverything() {
        setOpen(false)
        ProfileStore.clear(from: defaults)
        profile = nil
        shortRotation = false
        shortTimer = false
        cameraAssistance = false
        notificationsEnabled = true
        leaveEvent()
        blocked = []
        hasSeenSafety = false
        defaults.removeObject(forKey: Keys.hasSeenSafety)
        defaults.removeObject(forKey: Keys.termsAccepted)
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
            if notificationsEnabled, screenshotScene == nil {
                notifier.requestPermission()
            }
            debugLog("Toggle on for \(Int(duration / 60)) min" + (sessionIsDemo ? " (demo mode)" : ""))

            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
            if sessionIsDemo {
                startDemo()
            } else {
                bluetooth.setEventService(event?.serviceUUID)
                bluetooth.start()
            }
        } else {
            if finding != nil {
                endFinding(notifyPeer: true, notice: nil)
            }
            if connection != nil {
                leaveConnection()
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
            sendCounter = 0
            lastSequence = [:]
            isOpen = false
            debugLog("Toggle off")
        }
    }

    private func tick() {
        let now = Date()
        guard let session else { return }

        if expireIfNeeded() {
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

        if finding == nil, var current = connection {
            current.bio.expire(now: now)
            current.photo.expire(now: now)
            current.meet.expire(now: now)
            if current != connection {
                connection = current
            }
        }
    }

    /// Turns the toggle off if its time is up. The one-second timer does not run
    /// while iOS has the app suspended, so this is also checked whenever Bluetooth wakes it.
    @discardableResult
    private func expireIfNeeded() -> Bool {
        guard let session, Date() >= session.expiresAt else { return false }
        debugLog("Timer expired")
        setOpen(false)
        notice = "Your toggle turned itself off."
        notifyIfAway("MeetCute turned itself off", "Your two hours are up. Nobody can see you now.")
        return true
    }

    /// Bluetooth and notification prompts, asked from the last onboarding screen.
    func requestStartupPermissions(completion: @escaping () -> Void) {
        bluetooth.requestPermission()
        notifier.requestPermission(completion: completion)
    }

    private func notifyIfAway(_ title: String, _ body: String) {
        guard notificationsEnabled, !isForeground, screenshotScene == nil else { return }
        notifier.post(title: title, body: body)
    }

    func appBecameActive() {
        isForeground = true
        bluetooth.isBackground = false
        notifier.clear()
        expireIfNeeded()
        if let id = deferredFindingPeer {
            deferredFindingPeer = nil
            startFinding(with: id)
        }
    }

    func appMovedToBackground() {
        isForeground = false
        bluetooth.isBackground = true
        // A selfie that is on screen must not survive in the app switcher or in memory.
        finishViewingSelfie()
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

    /// True from a mutual wave until the connection or finding session ends.
    var isBusy: Bool {
        connection != nil || finding != nil
    }

    var isDemoSession: Bool {
        isOpen && sessionIsDemo
    }

    /// The received wave to show right now. Held back while connected to someone.
    var incomingWaver: NearbyPerson? {
        guard !isBusy else { return nil }
        return waves.values
            .filter { $0.direction == .received && $0.state == .pending }
            .sorted { $0.createdAt < $1.createdAt }
            .compactMap { person($0.peerID) }
            .first
    }

    func sendWave(to id: UUID) {
        guard isOpen, !isBusy, person(id) != nil else { return }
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
            demoReply(.waveBack, from: id, after: 2)
            return
        }
        bluetooth.setKeepOpen(true, for: id)
        send(.wave, to: id)
    }

    func waveBack(to id: UUID) {
        guard isOpen, !isBusy, let wave = waves[id],
              wave.direction == .received, wave.state == .pending, person(id) != nil
        else { return }
        debugLog("Waved back at \(person(id)?.firstName ?? "?")")
        send(.waveBack, to: id)
        startConnection(with: id)
    }

    /// Silent to the sender's user: their screen does not change.
    func decline(_ id: UUID) {
        guard var wave = waves[id], wave.direction == .received, wave.state == .pending else { return }
        wave.state = .declined
        waves[id] = wave
        // Nothing is sent. The waver cannot tell this from no answer.
    }

    private func expireWave(_ id: UUID) {
        guard waves.removeValue(forKey: id) != nil else { return }
        if connection?.peerID != id {
            bluetooth.setKeepOpen(false, for: id)
        }
    }

    private func send(
        _ type: HandshakeMessage.Kind, to id: UUID,
        token: Data? = nil, text: String? = nil, photo: Data? = nil
    ) {
        if sessionIsDemo {
            demoAnswer(type, from: id)
            return
        }
        guard let session, let recipient = person(id) else { return }
        sendCounter += 1
        let message = HandshakeMessage(type: type, seq: sendCounter, token: token, text: text, photo: photo)
        guard let plaintext = message.encoded(),
              let envelope = SecureEnvelope.seal(plaintext, from: session.agreementKey, to: recipient.publicKey)
        else {
            debugLog("Could not seal \(type.rawValue)")
            return
        }
        bluetooth.send(envelope, type: type, to: id)
    }

    // MARK: - Connection (after a mutual wave)

    private func startConnection(with id: UUID) {
        guard !isBusy, let person = person(id) else { return }
        waves[id] = nil
        connection = Connection(peerID: id, firstName: person.firstName)
        notice = nil
        bluetooth.setKeepOpen(true, for: id)
        debugLog("Connected with \(person.firstName)")
        notifyIfAway("\(person.firstName) and you both waved", "Open MeetCute to swap bios, swap selfies or meet.")
    }

    /// Ask for, or agree to, a bio swap, selfie swap or meet.
    func request(_ kind: ExchangeKind) {
        update(kind) { $0.localRequest() }
    }

    /// "Not now". Nothing is sent, so the other person just sees no answer.
    func declineRequest(_ kind: ExchangeKind) {
        guard var current = connection, finding == nil else { return }
        switch kind {
        case .bio: current.bio.localDecline()
        case .photo: current.photo.localDecline()
        case .meet: current.meet.localDecline()
        }
        connection = current
    }

    private func update(_ kind: ExchangeKind, _ change: (inout Exchange) -> Exchange.Outcome) {
        guard var current = connection, finding == nil else { return }
        let outcome: Exchange.Outcome
        switch kind {
        case .bio: outcome = change(&current.bio)
        case .photo: outcome = change(&current.photo)
        case .meet: outcome = change(&current.meet)
        }
        connection = current
        let id = current.peerID

        let messages: (request: HandshakeMessage.Kind, accept: HandshakeMessage.Kind)
        switch kind {
        case .bio: messages = (.bioRequest, .bioAccept)
        case .photo: messages = (.photoRequest, .photoAccept)
        case .meet: messages = (.meetRequest, .meetAccept)
        }

        switch outcome {
        case .nothing:
            return
        case .sendRequest:
            send(messages.request, to: id)
            return
        case .agreedSendAccept:
            send(messages.accept, to: id)
        case .agreed:
            break
        }

        // Both sides agreed.
        switch kind {
        case .bio:
            send(.bio, to: id, text: profile?.bio ?? "")
            notifyIfAway("\(current.firstName) agreed to swap bios", "Open MeetCute to read it.")
        case .photo:
            // Each person now takes a live selfie.
            notifyIfAway("\(current.firstName) agreed to swap selfies", "Open MeetCute to take yours.")
        case .meet:
            if isForeground {
                startFinding(with: id)
            } else {
                // Ultra Wideband only works with the app open.
                deferredFindingPeer = id
                notifyIfAway("\(current.firstName) wants to meet now", "Open MeetCute to be guided to each other.")
            }
        }
    }

    /// Notify about a request that just arrived, if the app is in the background.
    private func notifyRequest(_ kind: ExchangeKind) {
        guard let current = connection else { return }
        let name = current.firstName
        switch kind {
        case .bio where current.bio.phase == .requestedByThem:
            notifyIfAway("\(name) would like to swap bios", "Open MeetCute to answer.")
        case .photo where current.photo.phase == .requestedByThem:
            notifyIfAway("\(name) would like to swap live selfies", "Open MeetCute to answer.")
        case .meet where current.meet.phase == .requestedByThem:
            notifyIfAway("\(name) would like to meet now", "Open MeetCute to answer.")
        default:
            break
        }
    }

    /// Send a selfie that was just captured. It is not kept on this phone.
    func sendSelfie(_ jpeg: Data) {
        guard var current = connection, current.needsMySelfie, jpeg.count <= Connection.maxSelfieBytes else { return }
        current.mySelfieSent = true
        current.selfieProgress = sessionIsDemo ? nil : 0
        connection = current
        send(.photo, to: current.peerID, photo: jpeg)
    }

    /// Called when the view-once timer ends or the viewer closes. Wipes their selfie.
    func finishViewingSelfie() {
        guard var current = connection, current.theirSelfie != nil else { return }
        current.theirSelfie = nil
        current.selfieViewed = true
        connection = current
    }

    /// Called when this phone takes a screenshot or starts recording while their selfie is on screen.
    func reportScreenshot() {
        guard let current = connection else { return }
        debugLog("Screenshot taken while viewing a selfie")
        send(.screenshot, to: current.peerID)
    }

    /// Hide someone and ignore everything they send, until one of you starts a
    /// new session. There are no accounts, so a block cannot last longer than that.
    func block(_ id: UUID) {
        guard let target = person(id) else { return }
        blocked.insert(target.publicKey)
        debugLog("Blocked \(target.firstName)")
        if finding?.peerID == id {
            endFinding(notifyPeer: true, notice: nil)
        } else if connection?.peerID == id {
            leaveConnection()
        }
        removePerson(id, notice: nil)
    }

    func leaveConnection() {
        guard let current = connection, finding == nil else { return }
        send(.leave, to: current.peerID)
        closeConnection(notice: nil)
    }

    private func closeConnection(notice newNotice: String?) {
        guard let current = connection else { return }
        connection = nil
        deferredFindingPeer = nil
        stashedPeerToken = (false, nil)
        bluetooth.setKeepOpen(false, for: current.peerID)
        if let newNotice {
            notice = newNotice
        }
        debugLog("Connection closed")
    }

    // MARK: - Finding

    private func startFinding(with id: UUID) {
        guard finding == nil, connection?.peerID == id, let person = person(id) else { return }
        finding = FindingContext(peerID: id, firstName: person.firstName)
        debugLog("Finding started with \(person.firstName)")

        if sessionIsDemo {
            finder.startSimulated()
            return
        }
        finder.cameraAssistance = cameraAssistance
        let token = finder.start()
        send(.uwbToken, to: id, token: token)
        if stashedPeerToken.received {
            finder.receivePeerToken(stashedPeerToken.token)
            stashedPeerToken = (false, nil)
        }
    }

    func endFinding(notifyPeer: Bool = true, notice newNotice: String? = nil) {
        guard let context = finding else { return }
        if notifyPeer {
            send(.end, to: context.peerID)
        }
        finder.stop()
        finding = nil
        debugLog("Finding ended")
        closeConnection(notice: newNotice)
    }

    // MARK: - Bluetooth events

    private func handle(_ event: BluetoothEvent) {
        if expireIfNeeded() {
            return
        }
        switch event {
        case .peerRead(let handle):
            resolve(handle)
        case .peerSignal(let id, let rssi):
            guard let index = people.firstIndex(where: { $0.id == id }) else { return }
            people[index].rssi = rssi
            people[index].lastSeen = Date()
        case .peerLost(let id):
            removePerson(id, notice: "Lost contact with the other phone.")
        case .envelope(let envelope):
            receive(envelope)
        case .sendFailed(let id, let type):
            if type == .wave {
                // Let the user try again instead of waiting out a wave that never arrived.
                expireWave(id)
            }
            if type == .photo, var current = connection, current.peerID == id {
                // Let them take the selfie again.
                current.mySelfieSent = false
                current.selfieProgress = nil
                connection = current
            }
        case .sendProgress(let id, let type, let fraction):
            guard type == .photo, var current = connection, current.peerID == id else { return }
            current.selfieProgress = fraction >= 1 ? nil : fraction
            connection = current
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
        if blocked.contains(handle.publicKey) {
            removePerson(handle.peripheralID, notice: nil)
            return
        }
        guard let profile else {
            // Fails the filter (or no longer passes it): never in the list.
            removePerson(handle.peripheralID, notice: nil)
            return
        }

        // The same peripheral now presents a different key: it is a new session
        // (or a different phone), so nothing agreed with the old key carries over.
        if let existing = person(handle.peripheralID), existing.publicKey != handle.publicKey {
            removePerson(existing.id, notice: "Lost contact with the other phone.")
        }

        // iOS can hand the same phone a new peripheral identifier. Same public key
        // means same person, so move the row instead of adding a second one.
        if let old = people.first(where: { $0.publicKey == handle.publicKey && $0.id != handle.peripheralID }) {
            // A public key can be copied by anyone, so a newcomer never displaces
            // someone we have a wave or a connection with.
            if waves[old.id] != nil || connection?.peerID == old.id {
                debugLog("Ignored a second device presenting a key that is in use")
                bluetooth.forget(handle.peripheralID)
                return
            }
            people.removeAll { $0.id == old.id }
            if waves[old.id] != nil { waves[old.id] = nil }
            if finding?.peerID == old.id {
                endFinding(notifyPeer: false, notice: "Lost contact with the other phone.")
            }
            if connection?.peerID == old.id {
                closeConnection(notice: "Lost contact with the other phone.")
            }
            bluetooth.forget(old.id)
        }

        let rssi = bluetooth.smoothedRSSI(for: handle.peripheralID) ?? -70
        if let index = people.firstIndex(where: { $0.id == handle.peripheralID }) {
            people[index].rotatingID = handle.rotatingID
            people[index].publicKey = handle.publicKey
            people[index].firstName = profile.firstName
            people[index].gender = profile.gender
            people[index].interestedIn = profile.interestedIn
            people[index].lastSeen = Date()
        } else {
            people.append(NearbyPerson(
                id: handle.peripheralID,
                rotatingID: handle.rotatingID,
                publicKey: handle.publicKey,
                firstName: profile.firstName,
                gender: profile.gender,
                interestedIn: profile.interestedIn,
                rssi: rssi,
                lastSeen: Date()
            ))
            debugLog("\(profile.firstName) is nearby")
            if !isBusy {
                notifyIfAway("\(profile.firstName) is nearby", "They are open to a meet cute too. Open MeetCute to wave.")
            }
        }

        // Messages that arrived before we knew this key can be handled now.
        let waiting = unresolved
        unresolved = []
        for item in waiting {
            receive(item.envelope, receivedAt: item.receivedAt)
        }
    }

    private func removePerson(_ id: UUID, notice newNotice: String?) {
        if finding?.peerID == id {
            endFinding(notifyPeer: false, notice: newNotice)
        }
        if connection?.peerID == id {
            closeConnection(notice: newNotice)
        }
        waves[id] = nil
        people.removeAll { $0.id == id }
    }

    /// Authenticates a sealed message before anything acts on it. Only someone
    /// holding the private key of a person in our list can get past this.
    private func receive(_ envelope: Data, receivedAt: Date = Date()) {
        guard isOpen, let session, let senderKey = SecureEnvelope.senderKey(of: envelope) else { return }
        if blocked.contains(senderKey) {
            return
        }
        guard let sender = people.first(where: { $0.publicKey == senderKey }) else {
            // Unknown key: the sender may have just restarted its session.
            // Re-read everyone and try again when the reads come back.
            if unresolved.count < 20 {
                unresolved.append((envelope, receivedAt))
            }
            if Date().timeIntervalSince(lastForcedRefresh) > 5 {
                lastForcedRefresh = Date()
                bluetooth.refreshAll()
            }
            return
        }
        guard let plaintext = SecureEnvelope.open(envelope, me: session.agreementKey),
              let message = HandshakeMessage.decode(plaintext)
        else {
            debugLog("Rejected a message that failed authentication")
            return
        }
        guard message.seq > (lastSequence[senderKey] ?? 0) else {
            debugLog("Rejected a replayed message")
            return
        }
        lastSequence[senderKey] = message.seq
        handle(message, from: sender.id)
    }

    private func handle(_ message: HandshakeMessage, from id: UUID) {
        guard isOpen, let sender = person(id) else { return }
        let type = message.type
        debugLog("Received \(type.rawValue) from \(sender.firstName)")
        let isConnectedPeer = connection?.peerID == id

        switch type {
        case .wave:
            if isConnectedPeer { return }
            if let existing = waves[id] {
                if existing.direction == .sent, !isBusy {
                    // We waved at them too: that is mutual, so answer and connect.
                    send(.waveBack, to: id)
                    startConnection(with: id)
                }
                // A repeat of a wave we already hold (or declined) changes nothing.
                return
            }
            waves[id] = Wave(peerID: id, direction: .received, state: .pending, createdAt: Date())
            if !isBusy {
                notifyIfAway("\(sender.firstName) waved at you", "Open MeetCute to wave back.")
            }

        case .waveBack:
            guard !isBusy, let wave = waves[id],
                  wave.direction == .sent, wave.state == .pending
            else { return }
            startConnection(with: id)

        case .bioRequest:
            guard isConnectedPeer else { return }
            update(.bio) { $0.remoteRequest() }
            notifyRequest(.bio)
        case .bioAccept:
            guard isConnectedPeer else { return }
            update(.bio) { $0.remoteAccept() }
        case .bio:
            guard isConnectedPeer, connection?.bio.phase == .agreed, connection?.theirBio == nil else { return }
            connection?.theirBio = Profile.cleanBio(message.text ?? "")

        case .photoRequest:
            guard isConnectedPeer else { return }
            update(.photo) { $0.remoteRequest() }
            notifyRequest(.photo)
        case .photoAccept:
            guard isConnectedPeer else { return }
            update(.photo) { $0.remoteAccept() }
        case .photo:
            guard isConnectedPeer, connection?.photo.phase == .agreed, connection?.selfieViewed == false,
                  connection?.theirSelfie == nil,
                  let photo = message.photo, photo.count <= Connection.maxSelfieBytes
            else { return }
            connection?.theirSelfie = photo
            notifyIfAway("\(sender.firstName)'s selfie has arrived", "Open MeetCute to view it once.")
        case .screenshot:
            guard isConnectedPeer else { return }
            alertMessage = "\(sender.firstName) took a screenshot or screen recording while your selfie was on their screen."

        case .meetRequest:
            guard isConnectedPeer else { return }
            update(.meet) { $0.remoteRequest() }
            notifyRequest(.meet)
        case .meetAccept:
            guard isConnectedPeer else { return }
            update(.meet) { $0.remoteAccept() }

        case .leave:
            guard isConnectedPeer else { return }
            if finding != nil {
                endFinding(notifyPeer: false, notice: "\(sender.firstName) left.")
            } else {
                closeConnection(notice: "\(sender.firstName) left.")
            }
            notifyIfAway("\(sender.firstName) left", "The connection has ended.")

        case .uwbToken:
            if finding == nil, deferredFindingPeer == id {
                stashedPeerToken = (true, message.token)
                return
            }
            guard finding?.peerID == id else { return }
            finder.receivePeerToken(message.token)

        case .end:
            guard finding?.peerID == id else { return }
            endFinding(notifyPeer: false, notice: "\(sender.firstName) ended the session.")
        }
    }

    // MARK: - Demo mode

    static let demoBios = [
        "Designer from Lisbon, here for the weekend. Climbing, film cameras, and very strong opinions about pastel de nata.",
        "Nurse, born and raised here. I run by the river most mornings and I am always up for live music.",
    ]

    /// Demo mode: the fake person answers as if a `type` message had arrived from them.
    private func demoReply(_ type: HandshakeMessage.Kind, from id: UUID, after delay: TimeInterval,
                           text: String? = nil, photo: Data? = nil) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isDemoSession else { return }
            self.handle(HandshakeMessage(type: type, seq: 0, text: text, photo: photo), from: id)
        }
    }

    /// Demo mode: the fake person says yes to everything.
    private func demoAnswer(_ sent: HandshakeMessage.Kind, from id: UUID) {
        switch sent {
        case .bioRequest:
            demoReply(.bioAccept, from: id, after: 1.5)
            demoReply(.bio, from: id, after: 1.6, text: AppModel.demoBios[1])
        case .bioAccept:
            demoReply(.bio, from: id, after: 0.5, text: AppModel.demoBios[1])
        case .photoRequest:
            demoReply(.photoAccept, from: id, after: 1.5)
        case .photo:
            // An empty photo shows as a placeholder.
            demoReply(.photo, from: id, after: 1.5, photo: Data())
        case .meetRequest:
            demoReply(.meetAccept, from: id, after: 1.5)
        default:
            break
        }
    }

    /// Called by Home once it is on screen when a screenshot scene was requested.
    func enterScreenshotScene() {
        guard let scene = screenshotScene, scene != "onboarding", scene != "home-off" else { return }
        if scene.hasPrefix("event"), let sample = Event(typedCode: "PK7M2QX", name: "Friday Mixer") {
            joinEvent(sample)
        }
        setOpen(true)
        guard let first = people.first else { return }
        switch scene {
        case "connected-new":
            startConnection(with: first.id)
        case "connected":
            startConnection(with: first.id)
            request(.bio)
            update(.photo) { $0.remoteRequest() }
        case "finding":
            startConnection(with: first.id)
            update(.meet) { $0.localRequest() }
            update(.meet) { $0.remoteAccept() }
        default:
            break
        }
    }

    private func startDemo() {
        guard let me = profile else { return }
        let names: [Gender: [String]] = [
            .woman: ["Maya", "Elena", "Nora"],
            .man: ["Sam", "Theo", "Leo"],
        ]
        var fakes: [NearbyPerson] = []
        let signal: [Double] = [-52, -71, -86]
        for gender in Gender.allCases where purpose == .people || me.interestedIn.contains(gender) {
            for name in names[gender] ?? [] where fakes.count < 3 {
                fakes.append(NearbyPerson(
                    id: UUID(),
                    rotatingID: Data((0..<RotatingID.length).map { _ in UInt8.random(in: 0...255) }),
                    publicKey: Data((0..<SecureEnvelope.keyLength).map { _ in UInt8.random(in: 0...255) }),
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
                self.handle(HandshakeMessage(type: .wave, seq: 0), from: waver.id)
            }
        }
    }
}
