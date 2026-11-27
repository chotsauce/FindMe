import CoreBluetooth
import Foundation

enum BLEUUID {
    /// The open service: everyone not in an event.
    static let service = CBUUID(string: "C1BB67B8-6E19-405E-8384-ED997CF545D1")
    static let rotatingID = CBUUID(string: "9F477C52-2464-434E-9B20-29CD289900A0")
    static let profile = CBUUID(string: "A07EF7F5-72D6-4E8D-9866-BE9306B010BB")
    static let handshake = CBUUID(string: "F346F12A-DD99-4917-A0EE-05EE8A8B0033")
}

enum BluetoothEvent {
    /// The peer's ID and Profile characteristics were just read (first sight or refresh).
    case peerRead(PeerHandle)
    case peerSignal(peripheralID: UUID, smoothedRSSI: Double)
    /// Not seen for 30 seconds, or it stopped offering the service.
    case peerLost(peripheralID: UUID)
    /// A sealed message arrived on our Handshake characteristic. Not yet authenticated.
    case envelope(Data)
    case sendFailed(peripheralID: UUID, type: HandshakeMessage.Kind)
    /// Progress of a message that needs many writes (a selfie). 1 means delivered.
    case sendProgress(peripheralID: UUID, type: HandshakeMessage.Kind, fraction: Double)
    case stateChanged
}

struct PeerDebugInfo: Identifiable {
    let id: UUID
    let rotatingID: Data?
    let rawRSSI: Int?
    let smoothedRSSI: Double?
    let connection: String
}

/// Both Bluetooth roles in one place.
///
/// The one rule for the two-connections wrinkle: this phone always *sends* by
/// writing to the other phone's Handshake characteristic (central role) and
/// always *receives* on its own Handshake characteristic (peripheral role).
/// Every message carries the sender's rotating ID, so the receiver never has
/// to match a CBCentral to a CBPeripheral.
///
/// Everything runs on the main queue.
final class BluetoothService: NSObject, ObservableObject {
    static let peerTimeout: TimeInterval = 30
    private static let connectTimeout: TimeInterval = 10
    private static let sendTimeout: TimeInterval = 20

    var onEvent: ((BluetoothEvent) -> Void)?
    /// Supplies the value of the ID characteristic: the 16-byte rotating ID
    /// followed by the 32-byte session public key. Nil while the toggle is off.
    var currentID: () -> Data? = { nil }
    /// Supplies the value of the Profile characteristic.
    var profilePayload: () -> Data? = { nil }

    /// What this phone advertises and scans for. An event has its own, so
    /// people in it are invisible to everyone outside it. Set while stopped.
    private var serviceUUID = BLEUUID.service

    func setEventService(_ uuid: UUID?) {
        serviceUUID = uuid.map { CBUUID(nsuuid: $0) } ?? BLEUUID.service
    }

    @Published private(set) var stateText = "Not started"
    @Published private(set) var isAdvertising = false
    @Published private(set) var debugPeers: [PeerDebugInfo] = []

    private var central: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var wantsRunning = false
    private var isScanning = false
    private var serviceAdded = false
    private var links: [UUID: Link] = [:]
    private var maintenanceTimer: Timer?
    private var nextMessageID: UInt8 = 0
    private let reassembler = HandshakeReassembler()

    private struct Outgoing {
        let type: HandshakeMessage.Kind
        let payload: Data
        let deadline: Date
    }

    private final class Link {
        let peripheral: CBPeripheral
        var idCharacteristic: CBCharacteristic?
        var profileCharacteristic: CBCharacteristic?
        var handshakeCharacteristic: CBCharacteristic?

        var needsRead = true
        var readsPending = 0
        var freshID: Data?
        var freshProfile: Data?
        var rotatingID: Data?
        var publicKey: Data?
        var profileData: Data?

        var outbox: [Outgoing] = []
        var sending: Outgoing?
        var chunks: [Data] = []
        var chunkTotal = 0

        var keepOpen = false
        var smoother = RSSISmoother()
        var lastSeen = Date()
        var lastRSSIRead = Date.distantPast
        var connectStartedAt: Date?
        var failures = 0
        var nextAttemptAt = Date.distantPast

        init(peripheral: CBPeripheral) {
            self.peripheral = peripheral
        }

        var hasWork: Bool {
            needsRead || keepOpen || sending != nil || !outbox.isEmpty
        }

        var isReady: Bool {
            peripheral.state == .connected && handshakeCharacteristic != nil
        }

        func clearConnectionState() {
            idCharacteristic = nil
            profileCharacteristic = nil
            handshakeCharacteristic = nil
            readsPending = 0
            freshID = nil
            freshProfile = nil
            connectStartedAt = nil
            chunks = []
            if let interrupted = sending {
                outbox.insert(interrupted, at: 0)
                sending = nil
            }
        }
    }

    // MARK: - Public API

    /// A message for the user when Bluetooth cannot be used, otherwise nil.
    var problemText: String? {
        guard let central else { return nil }
        switch central.state {
        case .poweredOff: return "Bluetooth is turned off. Turn it on in Control Centre or Settings."
        case .unauthorized: return "MeetCute is not allowed to use Bluetooth. Allow it in Settings, MeetCute, Bluetooth."
        case .unsupported: return "This device does not support Bluetooth LE (the Simulator never does)."
        default: return nil
        }
    }

    /// Starts advertising and scanning. The first call creates the managers,
    /// which is what makes iOS show the Bluetooth permission prompt.
    /// Creates the managers, which makes iOS show the Bluetooth permission prompt,
    /// without starting to advertise or scan.
    func requestPermission() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: nil)
        }
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
        }
    }

    /// In the background iOS reports each nearby phone only once, so "not seen
    /// for 30 seconds" stops meaning "gone". Peers are kept until the app is back.
    var isBackground = false {
        didSet {
            guard oldValue, !isBackground else { return }
            let now = Date()
            for link in links.values {
                link.lastSeen = now
            }
        }
    }

    func start() {
        wantsRunning = true
        requestPermission()
        if maintenanceTimer == nil {
            maintenanceTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.maintain()
            }
        }
        beginCentralIfPossible()
        beginPeripheralIfPossible()
        publishState()
    }

    func stop() {
        wantsRunning = false
        maintenanceTimer?.invalidate()
        maintenanceTimer = nil

        if let central, central.state == .poweredOn {
            central.stopScan()
            for link in links.values where link.peripheral.state != .disconnected {
                central.cancelPeripheralConnection(link.peripheral)
            }
        }
        isScanning = false
        links.removeAll()

        if let peripheralManager, peripheralManager.state == .poweredOn {
            peripheralManager.stopAdvertising()
            peripheralManager.removeAllServices()
        }
        serviceAdded = false
        isAdvertising = false
        reassembler.reset()
        publishState()
        debugLog("Bluetooth stopped")
    }

    /// Re-read ID and Profile from every known peer (rotation window rolled over,
    /// or a message arrived from an ID we do not recognise).
    func refreshAll() {
        for link in links.values {
            link.needsRead = true
            advance(link)
        }
    }

    /// Queue an already sealed message. `type` is only used for progress and failure reports.
    func send(_ envelope: Data, type: HandshakeMessage.Kind, to peripheralID: UUID) {
        guard let link = links[peripheralID] else {
            onEvent?(.sendFailed(peripheralID: peripheralID, type: type))
            return
        }
        let deadline = Date().addingTimeInterval(BluetoothService.sendTimeout)
        link.outbox.append(Outgoing(type: type, payload: envelope, deadline: deadline))
        advance(link)
    }

    /// Hold the connection to this peer open (during a wave or a finding session).
    func setKeepOpen(_ keepOpen: Bool, for peripheralID: UUID) {
        guard let link = links[peripheralID] else { return }
        link.keepOpen = keepOpen
        advance(link)
    }

    func cachedProfileData(for peripheralID: UUID) -> Data? {
        links[peripheralID]?.profileData
    }

    func smoothedRSSI(for peripheralID: UUID) -> Double? {
        links[peripheralID]?.smoother.average
    }

    /// Forget a peer (its row was merged into another one).
    func forget(_ peripheralID: UUID) {
        guard let link = links.removeValue(forKey: peripheralID) else { return }
        if link.peripheral.state != .disconnected {
            central?.cancelPeripheralConnection(link.peripheral)
        }
    }

    // MARK: - Central: link state machine

    private func beginCentralIfPossible() {
        guard wantsRunning, let central, central.state == .poweredOn, !isScanning else { return }
        central.scanForPeripherals(
            withServices: [serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        isScanning = true
        debugLog("Scanning started")
    }

    /// Moves a link forward: connect if there is work, do the work once connected,
    /// disconnect when there is nothing left to do.
    private func advance(_ link: Link) {
        guard wantsRunning, let central, central.state == .poweredOn else { return }
        let peripheral = link.peripheral

        switch peripheral.state {
        case .disconnected:
            guard link.hasWork, Date() >= link.nextAttemptAt else { return }
            link.connectStartedAt = Date()
            central.connect(peripheral, options: nil)
            return
        case .connected:
            break
        default:
            return
        }

        guard link.isReady else { return }

        if link.needsRead, link.readsPending == 0 {
            guard let idCharacteristic = link.idCharacteristic,
                  let profileCharacteristic = link.profileCharacteristic
            else {
                fail(link, reason: "characteristics missing")
                return
            }
            link.readsPending = 2
            link.freshID = nil
            link.freshProfile = nil
            peripheral.readValue(for: idCharacteristic)
            peripheral.readValue(for: profileCharacteristic)
        }

        if link.sending == nil, !link.outbox.isEmpty, let handshake = link.handshakeCharacteristic {
            let next = link.outbox.removeFirst()
            let maxChunk = min(peripheral.maximumWriteValueLength(for: .withoutResponse), 500)
            nextMessageID &+= 1
            link.chunks = HandshakeChunker.split(next.payload, messageID: nextMessageID, maxChunkSize: maxChunk)
            if link.chunks.isEmpty {
                onEvent?(.sendFailed(peripheralID: peripheral.identifier, type: next.type))
            } else {
                link.sending = next
                link.chunkTotal = link.chunks.count
                peripheral.writeValue(link.chunks.removeFirst(), for: handshake, type: .withResponse)
            }
        }

        if !link.hasWork, link.readsPending == 0 {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    private func fail(_ link: Link, reason: String) {
        link.failures += 1
        link.nextAttemptAt = Date().addingTimeInterval(min(Double(link.failures), 8))
        debugLog("Peer \(shortName(link)): \(reason)")
        if link.peripheral.state != .disconnected {
            central?.cancelPeripheralConnection(link.peripheral)
        }
    }

    private func maintain() {
        guard wantsRunning, let central, central.state == .poweredOn else { return }
        let now = Date()

        for (id, link) in links {
            let peripheral = link.peripheral

            // Drop queued messages that could not be delivered in time.
            let expired = link.outbox.filter { $0.deadline <= now }
            if !expired.isEmpty {
                link.outbox.removeAll { $0.deadline <= now }
                for item in expired {
                    debugLog("Could not deliver \(item.type.rawValue) to \(shortName(link))")
                    onEvent?(.sendFailed(peripheralID: id, type: item.type))
                }
            }

            if peripheral.state == .connected {
                link.lastSeen = now
                if now.timeIntervalSince(link.lastRSSIRead) >= 2 {
                    link.lastRSSIRead = now
                    peripheral.readRSSI()
                }
            } else if peripheral.state == .connecting,
                      let started = link.connectStartedAt,
                      now.timeIntervalSince(started) > BluetoothService.connectTimeout {
                central.cancelPeripheralConnection(peripheral)
                link.clearConnectionState()
                fail(link, reason: "connect timed out")
            }

            if !isBackground, peripheral.state != .connected,
               now.timeIntervalSince(link.lastSeen) > BluetoothService.peerTimeout {
                if peripheral.state != .disconnected {
                    central.cancelPeripheralConnection(peripheral)
                }
                links[id] = nil
                debugLog("Peer \(shortName(link)) lost")
                onEvent?(.peerLost(peripheralID: id))
                continue
            }

            advance(link)
        }
        publishDebugPeers()
    }

    private func shortName(_ link: Link) -> String {
        if let id = link.rotatingID {
            return String(id.hexString.prefix(8))
        }
        return String(link.peripheral.identifier.uuidString.prefix(8))
    }

    // MARK: - Peripheral: service and advertising

    private func beginPeripheralIfPossible() {
        guard wantsRunning, let peripheralManager, peripheralManager.state == .poweredOn, !serviceAdded else { return }
        serviceAdded = true

        let idCharacteristic = CBMutableCharacteristic(
            type: BLEUUID.rotatingID, properties: [.read], value: nil, permissions: [.readable])
        let profileCharacteristic = CBMutableCharacteristic(
            type: BLEUUID.profile, properties: [.read], value: nil, permissions: [.readable])
        let handshakeCharacteristic = CBMutableCharacteristic(
            type: BLEUUID.handshake, properties: [.write], value: nil, permissions: [.writeable])

        let service = CBMutableService(type: serviceUUID, primary: true)
        service.characteristics = [idCharacteristic, profileCharacteristic, handshakeCharacteristic]
        peripheralManager.removeAllServices()
        peripheralManager.add(service)
    }

    // MARK: - Debug state

    private func publishState() {
        var parts: [String] = []
        parts.append("central \(describe(central?.state))")
        parts.append("peripheral \(describe(peripheralManager?.state))")
        parts.append(isScanning ? "scanning" : "not scanning")
        parts.append(isAdvertising ? "advertising" : "not advertising")
        stateText = parts.joined(separator: ", ")
        onEvent?(.stateChanged)
    }

    private func describe(_ state: CBManagerState?) -> String {
        guard let state else { return "not created" }
        switch state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "off"
        case .poweredOn: return "on"
        @unknown default: return "other"
        }
    }

    private func describe(_ state: CBPeripheralState) -> String {
        switch state {
        case .disconnected: return "disconnected"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnecting: return "disconnecting"
        @unknown default: return "other"
        }
    }

    private func publishDebugPeers() {
        debugPeers = links.values
            .map { link in
                PeerDebugInfo(
                    id: link.peripheral.identifier,
                    rotatingID: link.rotatingID,
                    rawRSSI: link.smoother.latest,
                    smoothedRSSI: link.smoother.average,
                    connection: describe(link.peripheral.state)
                )
            }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private func recordRSSI(_ value: Int, for link: Link) {
        // 127 means "not available"; anything at or above 0 is not a real reading.
        guard value < 0, value > -120 else { return }
        link.smoother.add(value)
        link.lastSeen = Date()
        if let average = link.smoother.average {
            onEvent?(.peerSignal(peripheralID: link.peripheral.identifier, smoothedRSSI: average))
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothService: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        debugLog("Central state: \(describe(central.state))")
        if central.state == .poweredOn {
            beginCentralIfPossible()
        } else {
            isScanning = false
            for id in links.keys {
                onEvent?(.peerLost(peripheralID: id))
            }
            links.removeAll()
        }
        publishState()
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard wantsRunning else { return }
        let link: Link
        if let existing = links[peripheral.identifier] {
            link = existing
        } else {
            link = Link(peripheral: peripheral)
            links[peripheral.identifier] = link
            debugLog("Discovered peripheral \(peripheral.identifier.uuidString.prefix(8))")
        }
        link.lastSeen = Date()
        recordRSSI(RSSI.intValue, for: link)
        advance(link)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard links[peripheral.identifier] != nil else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.delegate = self
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        link.clearConnectionState()
        fail(link, reason: "connect failed: \(error?.localizedDescription ?? "unknown")")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        link.clearConnectionState()
        if error != nil, link.hasWork {
            link.failures += 1
            link.nextAttemptAt = Date().addingTimeInterval(1)
        }
        // The maintenance timer reconnects if there is still work to do.
    }
}

// MARK: - CBPeripheralDelegate

extension BluetoothService: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            fail(link, reason: "service not found")
            return
        }
        peripheral.discoverCharacteristics(
            [BLEUUID.rotatingID, BLEUUID.profile, BLEUUID.handshake], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid {
            case BLEUUID.rotatingID: link.idCharacteristic = characteristic
            case BLEUUID.profile: link.profileCharacteristic = characteristic
            case BLEUUID.handshake: link.handshakeCharacteristic = characteristic
            default: break
            }
        }
        guard link.handshakeCharacteristic != nil else {
            fail(link, reason: "handshake characteristic not found")
            return
        }
        advance(link)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier], link.readsPending > 0 else { return }
        if error == nil {
            if characteristic.uuid == BLEUUID.rotatingID {
                link.freshID = characteristic.value
            } else if characteristic.uuid == BLEUUID.profile {
                link.freshProfile = characteristic.value
            }
        }
        link.readsPending -= 1
        guard link.readsPending == 0 else { return }

        let expected = RotatingID.length + SecureEnvelope.keyLength
        guard let identity = link.freshID, identity.count == expected, let profile = link.freshProfile else {
            fail(link, reason: "could not read ID and profile")
            return
        }
        let id = Data(identity.prefix(RotatingID.length))
        let publicKey = Data(identity.suffix(SecureEnvelope.keyLength))
        link.rotatingID = id
        link.publicKey = publicKey
        link.profileData = profile
        link.needsRead = false
        link.failures = 0
        debugLog("Read peer \(shortName(link))")
        onEvent?(.peerRead(PeerHandle(peripheralID: peripheral.identifier, rotatingID: id, publicKey: publicKey)))
        advance(link)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier], let sending = link.sending else { return }
        if let error {
            link.sending = nil
            link.chunks = []
            debugLog("Write of \(sending.type.rawValue) failed: \(error.localizedDescription)")
            onEvent?(.sendFailed(peripheralID: peripheral.identifier, type: sending.type))
        } else if !link.chunks.isEmpty, let handshake = link.handshakeCharacteristic {
            if link.chunkTotal > 8 {
                let fraction = 1 - Double(link.chunks.count) / Double(link.chunkTotal)
                onEvent?(.sendProgress(peripheralID: peripheral.identifier, type: sending.type, fraction: fraction))
            }
            peripheral.writeValue(link.chunks.removeFirst(), for: handshake, type: .withResponse)
            return
        } else {
            link.sending = nil
            onEvent?(.sendProgress(peripheralID: peripheral.identifier, type: sending.type, fraction: 1))
            debugLog("Sent \(sending.type.rawValue) to \(shortName(link))")
        }
        advance(link)
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil, let link = links[peripheral.identifier] else { return }
        recordRSSI(RSSI.intValue, for: link)
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // The other phone turned its toggle off while we were connected.
        guard invalidatedServices.contains(where: { $0.uuid == serviceUUID }),
              let link = links.removeValue(forKey: peripheral.identifier)
        else { return }
        central?.cancelPeripheralConnection(peripheral)
        debugLog("Peer \(shortName(link)) stopped offering the service")
        onEvent?(.peerLost(peripheralID: peripheral.identifier))
    }
}

// MARK: - CBPeripheralManagerDelegate

extension BluetoothService: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        debugLog("Peripheral state: \(describe(peripheral.state))")
        if peripheral.state == .poweredOn {
            beginPeripheralIfPossible()
        } else {
            serviceAdded = false
            isAdvertising = false
        }
        publishState()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            serviceAdded = false
            debugLog("Adding service failed: \(error.localizedDescription)")
            return
        }
        guard wantsRunning else { return }
        // Service UUID only: no local name, no profile data.
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceUUID]])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            debugLog("Advertising failed: \(error.localizedDescription)")
        } else {
            debugLog("Advertising started")
        }
        isAdvertising = error == nil && wantsRunning
        publishState()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        let value: Data?
        switch request.characteristic.uuid {
        case BLEUUID.rotatingID: value = currentID()
        case BLEUUID.profile: value = profilePayload()
        default: value = nil
        }
        guard wantsRunning, let value else {
            peripheral.respond(to: request, withResult: .readNotPermitted)
            return
        }
        guard request.offset <= value.count else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = value.subdata(in: (value.startIndex + request.offset)..<value.endIndex)
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        guard wantsRunning else {
            peripheral.respond(to: first, withResult: .writeNotPermitted)
            return
        }
        peripheral.respond(to: first, withResult: .success)

        for request in requests where request.characteristic.uuid == BLEUUID.handshake {
            guard request.offset == 0, let chunk = request.value,
                  let payload = reassembler.accept(chunk, from: request.central.identifier)
            else { continue }
            onEvent?(.envelope(payload))
        }
    }
}
