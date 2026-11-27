import CryptoKit
import XCTest
@testable import MeetCute

final class CompatibilityTests: XCTestCase {
    private func profile(_ gender: Gender, _ interestedIn: Set<Gender>) -> Profile {
        Profile(firstName: "Test", gender: gender, interestedIn: interestedIn)
    }

    func testMutualInterestIsCompatible() {
        XCTAssertTrue(isCompatible(profile(.woman, [.man]), profile(.man, [.woman])))
        XCTAssertTrue(isCompatible(profile(.woman, [.woman, .man]), profile(.woman, [.woman])))
    }

    func testOneWayInterestIsNotCompatible() {
        let a = profile(.woman, [.man])
        let b = profile(.man, [.man])
        XCTAssertFalse(isCompatible(a, b))
        XCTAssertFalse(isCompatible(b, a))
    }

    func testNoInterestIsNotCompatible() {
        XCTAssertFalse(isCompatible(profile(.woman, [.woman]), profile(.man, [.man])))
    }

    func testSanitizedTrimsAndRejectsEmpty() {
        let padded = Profile(firstName: "  Sam \n", gender: .man, interestedIn: [.woman])
        XCTAssertEqual(padded.sanitized()?.firstName, "Sam")
        XCTAssertNil(Profile(firstName: "   ", gender: .man, interestedIn: [.woman]).sanitized())
        XCTAssertNil(Profile(firstName: "Sam", gender: .man, interestedIn: []).sanitized())
        let long = Profile(firstName: String(repeating: "a", count: 100), gender: .man, interestedIn: [.woman])
        XCTAssertEqual(long.sanitized()?.firstName.count, Profile.maxNameLength)
    }

    func testBioIsTrimmedCappedAndNeverBroadcast() throws {
        let secret = "Climber from Lisbon"
        let mine = Profile(firstName: "Sam", gender: .man, interestedIn: [.woman],
                           bio: "  " + secret + String(repeating: "x", count: 300))
        let clean = try XCTUnwrap(mine.sanitized())
        XCTAssertEqual(clean.bio.count, Profile.maxBioLength)
        XCTAssertTrue(clean.bio.hasPrefix(secret))

        let broadcast = try JSONEncoder().encode(clean.publicCopy)
        XCTAssertFalse(try XCTUnwrap(String(data: broadcast, encoding: .utf8)).contains("Lisbon"))
        XCTAssertEqual(clean.publicCopy.firstName, "Sam")
    }

    func testProfileWithoutBioStillDecodes() throws {
        let old = Data(#"{"firstName":"Sam","gender":"man","interestedIn":["woman"]}"#.utf8)
        let profile = try JSONDecoder().decode(Profile.self, from: old)
        XCTAssertEqual(profile.bio, "")
        XCTAssertEqual(profile.interestedIn, [.woman])
    }

    func testMeetingPeopleIgnoresGenderButNeedsSamePurpose() {
        var a = profile(.woman, [.man])
        var b = profile(.woman, [.man])
        XCTAssertFalse(isCompatible(a, b))
        a.purpose = .people
        XCTAssertFalse(isCompatible(a, b), "one dating, one meeting people")
        XCTAssertFalse(isCompatible(b, a))
        b.purpose = .people
        XCTAssertTrue(isCompatible(a, b))
        XCTAssertEqual(a.sanitized()?.purpose, .people)
        XCTAssertEqual(a.publicCopy.purpose, .people)
    }

    func testEventCodesAndQRPayload() throws {
        let hosted = Event(name: "  Friday Mixer ", purpose: .people)
        XCTAssertEqual(hosted.code.count, Event.codeLength)
        XCTAssertEqual(hosted.purpose, .people)
        XCTAssertEqual(hosted.name, "Friday Mixer")
        XCTAssertEqual(Event(name: "Singles night", purpose: .dating).purpose, .dating)

        let scanned = try XCTUnwrap(Event(qrPayload: hosted.qrPayload))
        XCTAssertEqual(scanned, hosted)
        XCTAssertEqual(scanned.serviceUUID, hosted.serviceUUID)

        let typed = try XCTUnwrap(Event(typedCode: " pk7m-2qx "))
        XCTAssertEqual(typed.code, "PK7M2QX")
        XCTAssertEqual(typed.displayCode, "PK7M 2QX")
        XCTAssertEqual(typed.name, "Event PK7M2QX")
        XCTAssertNotEqual(typed.serviceUUID, hosted.serviceUUID)

        XCTAssertNil(Event(typedCode: "ABC"))
        XCTAssertNil(Event(typedCode: "XK7M2QX"), "must start with D or P")
        XCTAssertNil(Event(typedCode: "PK7M2Q0"), "0 is not in the alphabet")
        XCTAssertNil(Event(qrPayload: "https://example.com"))
        XCTAssertNotNil(QRCode.image(for: hosted.qrPayload))
    }

    func testEventNameWithColonSurvivesQR() throws {
        let hosted = Event(name: "Run club: Sunday", purpose: .people)
        XCTAssertEqual(try XCTUnwrap(Event(qrPayload: hosted.qrPayload)).name, "Run club: Sunday")
    }

    func testProfileSurvivesJSONRoundTrip() throws {
        let original = profile(.man, [.woman, .man])
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: data), original)
    }

    func testProfileStoreRoundTrip() throws {
        let suite = "MeetCuteTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(ProfileStore.load(from: defaults))
        let saved = profile(.woman, [.man])
        ProfileStore.save(saved, to: defaults)
        XCTAssertEqual(ProfileStore.load(from: defaults), saved)
        ProfileStore.clear(from: defaults)
        XCTAssertNil(ProfileStore.load(from: defaults))
    }
}

final class RotatingIDTests: XCTestCase {
    func testIDIsSixteenBytesAndStableWithinWindow() {
        let key = SymmetricKey(size: .bits256)
        let id = RotatingID.id(key: key, window: 42)
        XCTAssertEqual(id.count, 16)
        XCTAssertEqual(id, RotatingID.id(key: key, window: 42))
    }

    func testIDChangesWithWindowAndKey() {
        let key = SymmetricKey(size: .bits256)
        XCTAssertNotEqual(RotatingID.id(key: key, window: 42), RotatingID.id(key: key, window: 43))
        XCTAssertNotEqual(RotatingID.id(key: key, window: 42),
                          RotatingID.id(key: SymmetricKey(size: .bits256), window: 42))
    }

    func testIDMatchesHMACDefinition() {
        let key = SymmetricKey(data: Data(repeating: 7, count: 32))
        let window: UInt64 = 2_900_000
        let message = Data((0..<8).map { UInt8(truncatingIfNeeded: window >> (8 * (7 - UInt64($0)))) })
        let expected = Data(HMAC<SHA256>.authenticationCode(for: message, using: key)).prefix(16)
        XCTAssertEqual(RotatingID.id(key: key, window: window), expected)
    }

    func testWindowNumber() {
        let date = Date(timeIntervalSince1970: 1_800_000_125)
        XCTAssertEqual(RotatingID.windowNumber(at: date, windowLength: 600), 3_000_000)
        XCTAssertEqual(RotatingID.windowNumber(at: date, windowLength: 60), 30_000_002)
        XCTAssertEqual(RotatingID.windowNumber(at: date.addingTimeInterval(474), windowLength: 600), 3_000_000)
        XCTAssertEqual(RotatingID.windowNumber(at: date.addingTimeInterval(475), windowLength: 600), 3_000_001)
    }

    func testSecondsUntilNextWindow() {
        let date = Date(timeIntervalSince1970: 1_800_000_125)
        XCTAssertEqual(RotatingID.secondsUntilNextWindow(at: date, windowLength: 600), 475)
        XCTAssertEqual(RotatingID.secondsUntilNextWindow(at: date, windowLength: 60), 55)
    }

    func testSessionExpiry() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let session = Session(duration: 7200, now: now)
        XCTAssertEqual(session.expiresAt.timeIntervalSince(session.startedAt), 7200)
        XCTAssertEqual(session.key.bitCount, 256)
    }
}

final class HandshakeTests: XCTestCase {
    private let sender = UUID()

    func testMessageRoundTrip() throws {
        let message = HandshakeMessage(type: .uwbToken, seq: 7, token: Data(repeating: 9, count: 400))
        let data = try XCTUnwrap(message.encoded())
        XCTAssertEqual(HandshakeMessage.decode(data), message)

        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "uwbToken")
    }

    func testUnknownTypeIsRejected() {
        let data = Data(#"{"type":"poke","seq":1}"#.utf8)
        XCTAssertNil(HandshakeMessage.decode(data))
    }

    func testSmallPayloadIsOneChunk() {
        let payload = Data("hello".utf8)
        let chunks = HandshakeChunker.split(payload, messageID: 5, maxChunkSize: 180)
        XCTAssertEqual(chunks.count, 1)
        XCTAssertEqual(HandshakeReassembler().accept(chunks[0], from: sender), payload)
    }

    func testLargePayloadSplitsAndReassembles() {
        let payload = Data((0..<1000).map { UInt8($0 % 251) })
        let chunks = HandshakeChunker.split(payload, messageID: 1, maxChunkSize: 20)
        XCTAssertEqual(chunks.count, 67)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 20 })

        let reassembler = HandshakeReassembler()
        var result: Data?
        for chunk in chunks {
            XCTAssertNil(result)
            result = reassembler.accept(chunk, from: sender)
        }
        XCTAssertEqual(result, payload)
    }

    func testChunksFromDifferentSendersDoNotMix() {
        let a = Data(repeating: 0xAA, count: 30)
        let b = Data(repeating: 0xBB, count: 30)
        let chunksA = HandshakeChunker.split(a, messageID: 1, maxChunkSize: 20)
        let chunksB = HandshakeChunker.split(b, messageID: 1, maxChunkSize: 20)
        let other = UUID()
        let reassembler = HandshakeReassembler()

        XCTAssertNil(reassembler.accept(chunksA[0], from: sender))
        XCTAssertNil(reassembler.accept(chunksB[0], from: other))
        XCTAssertEqual(reassembler.accept(chunksA[1], from: sender), a)
        XCTAssertEqual(reassembler.accept(chunksB[1], from: other), b)
    }

    func testSplitWorksOnADataSlice() {
        let backing = Data((0..<100).map { UInt8($0) })
        let slice = backing[40..<90]
        let chunks = HandshakeChunker.split(slice, messageID: 2, maxChunkSize: 13)
        let reassembler = HandshakeReassembler()
        let result = chunks.compactMap { reassembler.accept($0, from: sender) }.last
        XCTAssertEqual(result, Data(slice))
    }

    func testMalformedChunksAreIgnored() {
        let reassembler = HandshakeReassembler()
        XCTAssertNil(reassembler.accept(Data([1, 0, 2, 0]), from: sender))
        XCTAssertNil(reassembler.accept(Data([1, 0, 5, 0, 2, 0xFF]), from: sender))
        XCTAssertNil(reassembler.accept(Data([1, 0, 0, 0, 0, 0xFF]), from: sender))
        XCTAssertNil(reassembler.accept(Data([1, 0, 0, 0xFF, 0xFF, 0xFF]), from: sender))
    }

    func testSelfieSizedMessageSurvivesChunking() throws {
        let photo = Data((0..<40_000).map { _ in UInt8.random(in: 0...255) })
        let message = HandshakeMessage(type: .photo, seq: 3, photo: photo)
        let payload = try XCTUnwrap(message.encoded())
        let chunks = HandshakeChunker.split(payload, messageID: 9, maxChunkSize: 182)
        XCTAssertGreaterThan(chunks.count, 255)

        let reassembler = HandshakeReassembler()
        let result = chunks.compactMap { reassembler.accept($0, from: sender) }.last
        XCTAssertEqual(result.flatMap(HandshakeMessage.decode), message)
    }
}

final class SecureEnvelopeTests: XCTestCase {
    private let alice = Curve25519.KeyAgreement.PrivateKey()
    private let bob = Curve25519.KeyAgreement.PrivateKey()
    private let mallory = Curve25519.KeyAgreement.PrivateKey()
    private let secret = Data("wave".utf8)

    private func publicKey(_ key: Curve25519.KeyAgreement.PrivateKey) -> Data {
        key.publicKey.rawRepresentation
    }

    func testRoundTripAndSenderIsNamed() throws {
        let envelope = try XCTUnwrap(SecureEnvelope.seal(secret, from: bob, to: publicKey(alice)))
        XCTAssertEqual(SecureEnvelope.senderKey(of: envelope), publicKey(bob))
        XCTAssertEqual(SecureEnvelope.open(envelope, me: alice), secret)
        XCTAssertNil(envelope.range(of: secret), "the message must not travel in the clear")
    }

    func testCannotForgeAnotherSender() throws {
        // Mallory knows Bob's public key (anyone can read it) but not his private key.
        let fromMallory = try XCTUnwrap(SecureEnvelope.seal(secret, from: mallory, to: publicKey(alice)))
        let forged = publicKey(bob) + fromMallory.dropFirst(SecureEnvelope.keyLength)
        XCTAssertNil(SecureEnvelope.open(forged, me: alice))
    }

    func testCannotBounceAMessageBackAtItsSender() throws {
        // Alice's own message to Bob, relabelled as coming from Bob.
        let toBob = try XCTUnwrap(SecureEnvelope.seal(secret, from: alice, to: publicKey(bob)))
        let reflected = publicKey(bob) + toBob.dropFirst(SecureEnvelope.keyLength)
        XCTAssertNil(SecureEnvelope.open(reflected, me: alice))
        XCTAssertNil(SecureEnvelope.open(toBob, me: alice))
    }

    func testOnlyTheRecipientCanOpen() throws {
        let toAlice = try XCTUnwrap(SecureEnvelope.seal(secret, from: bob, to: publicKey(alice)))
        XCTAssertNil(SecureEnvelope.open(toAlice, me: mallory))
    }

    func testTamperingIsDetected() throws {
        var envelope = try XCTUnwrap(SecureEnvelope.seal(secret, from: bob, to: publicKey(alice)))
        envelope[envelope.count - 1] ^= 0x01
        XCTAssertNil(SecureEnvelope.open(envelope, me: alice))
        XCTAssertNil(SecureEnvelope.open(Data(count: 10), me: alice))
        XCTAssertNil(SecureEnvelope.seal(secret, from: bob, to: Data(count: 5)))
    }

    func testIdentityPayloadSplitsIntoIDAndKey() {
        let session = Session(duration: 60)
        XCTAssertEqual(session.publicKey.count, SecureEnvelope.keyLength)
        XCTAssertNotEqual(session.publicKey, Session(duration: 60).publicKey)
    }
}

final class ExchangeTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testRequestThenAcceptAgrees() {
        var asker = Exchange()
        var answerer = Exchange()
        XCTAssertEqual(asker.localRequest(now: start), .sendRequest)
        XCTAssertEqual(answerer.remoteRequest(now: start), .nothing)
        XCTAssertEqual(answerer.phase, .requestedByThem)
        XCTAssertEqual(answerer.localRequest(now: start), .agreedSendAccept)
        XCTAssertEqual(asker.remoteAccept(now: start), .agreed)
        XCTAssertEqual(asker.phase, .agreed)
        XCTAssertEqual(answerer.phase, .agreed)
    }

    func testBothAskingAtOnceAgreesOnBothSides() {
        var a = Exchange()
        var b = Exchange()
        _ = a.localRequest(now: start)
        _ = b.localRequest(now: start)
        XCTAssertEqual(a.remoteRequest(now: start), .agreedSendAccept)
        XCTAssertEqual(b.remoteRequest(now: start), .agreedSendAccept)
        XCTAssertEqual(a.remoteAccept(now: start), .nothing)
        XCTAssertEqual(a.phase, .agreed)
        XCTAssertEqual(b.phase, .agreed)
    }

    func testDeclineIsSilentAndRequestLapses() {
        var asker = Exchange()
        var answerer = Exchange()
        _ = asker.localRequest(now: start)
        _ = answerer.remoteRequest(now: start)
        answerer.localDecline(now: start)
        XCTAssertEqual(answerer.phase, .idle)
        // The asker hears nothing and still shows "asked" until the timeout.
        asker.expire(now: start.addingTimeInterval(119))
        XCTAssertEqual(asker.phase, .requestedByMe)
        asker.expire(now: start.addingTimeInterval(120))
        XCTAssertEqual(asker.phase, .idle)
    }

    func testAcceptWithoutRequestIsIgnored() {
        var exchange = Exchange()
        XCTAssertEqual(exchange.remoteAccept(now: start), .nothing)
        XCTAssertEqual(exchange.phase, .idle)
    }

    func testAgreementDoesNotExpire() {
        var exchange = Exchange()
        _ = exchange.remoteRequest(now: start)
        _ = exchange.localRequest(now: start)
        exchange.expire(now: start.addingTimeInterval(1000))
        XCTAssertEqual(exchange.phase, .agreed)
    }

    func testSelfieOnlyViewableAfterMineIsSent() {
        var connection = Connection(peerID: UUID(), firstName: "Sam")
        _ = connection.photo.remoteRequest(now: start)
        _ = connection.photo.localRequest(now: start)
        connection.theirSelfie = Data([1])
        XCTAssertTrue(connection.needsMySelfie)
        XCTAssertFalse(connection.canViewSelfie)
        connection.mySelfieSent = true
        connection.selfieProgress = 0.5
        XCTAssertFalse(connection.canViewSelfie)
        connection.selfieProgress = nil
        XCTAssertTrue(connection.canViewSelfie)
        connection.theirSelfie = nil
        connection.selfieViewed = true
        XCTAssertFalse(connection.canViewSelfie)
    }
}

final class SignalTests: XCTestCase {
    func testDistanceLabelThresholds() {
        XCTAssertEqual(DistanceLabel(smoothedRSSI: -45), .veryClose)
        XCTAssertEqual(DistanceLabel(smoothedRSSI: -59.9), .veryClose)
        XCTAssertEqual(DistanceLabel(smoothedRSSI: -60), .nearby)
        XCTAssertEqual(DistanceLabel(smoothedRSSI: -80), .nearby)
        XCTAssertEqual(DistanceLabel(smoothedRSSI: -80.1), .inRange)
    }

    func testSmootherAveragesLastFive() {
        var smoother = RSSISmoother()
        XCTAssertNil(smoother.average)
        for value in [-90, -50, -60, -70, -80, -40] {
            smoother.add(value)
        }
        XCTAssertEqual(smoother.samples, [-50, -60, -70, -80, -40])
        XCTAssertEqual(smoother.average, -60)
        XCTAssertEqual(smoother.latest, -40)
    }

    func testWaveTimeout() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let wave = Wave(peerID: UUID(), direction: .sent, state: .pending, createdAt: start)
        XCTAssertFalse(wave.isExpired(at: start.addingTimeInterval(119)))
        XCTAssertTrue(wave.isExpired(at: start.addingTimeInterval(120)))
    }

    func testProximityTicks() {
        XCTAssertFalse(ProximityTicks.crossed(from: nil, to: 2))
        XCTAssertTrue(ProximityTicks.crossed(from: 3.2, to: 2.9))
        XCTAssertFalse(ProximityTicks.crossed(from: 2.9, to: 2.5))
        XCTAssertTrue(ProximityTicks.crossed(from: 1.0, to: 0.9))
        XCTAssertTrue(ProximityTicks.crossed(from: 0.35, to: 0.2))
        XCTAssertFalse(ProximityTicks.crossed(from: 0.9, to: 1.2))
    }

    func testDistanceFormat() {
        XCTAssertEqual(DistanceFormat.text(metres: 2.34, usesFeet: false), "2.3 m")
        XCTAssertEqual(DistanceFormat.text(metres: 12.6, usesFeet: false), "13 m")
        XCTAssertEqual(DistanceFormat.text(metres: 1, usesFeet: true), "3.3 ft")
        XCTAssertEqual(DistanceFormat.text(metres: 5, usesFeet: true), "16 ft")
    }

    func testRowStatusHidesDecline() {
        let id = UUID()
        let pending = Wave(peerID: id, direction: .sent, state: .pending, createdAt: Date())
        let declined = Wave(peerID: id, direction: .sent, state: .declined, createdAt: Date())
        XCTAssertEqual(PersonRow.status(for: pending), PersonRow.status(for: declined))
    }
}

final class ResolverTests: XCTestCase {
    func testLocalResolverFiltersBothWays() async throws {
        let me = Profile(firstName: "Me", gender: .woman, interestedIn: [.man])
        let peers: [UUID: Profile] = [
            UUID(): Profile(firstName: " Sam ", gender: .man, interestedIn: [.woman]),
            UUID(): Profile(firstName: "Theo", gender: .man, interestedIn: [.man]),
            UUID(): Profile(firstName: "Maya", gender: .woman, interestedIn: [.woman]),
        ]
        let resolver = LocalResolver(
            profileData: { id in peers[id].flatMap { try? JSONEncoder().encode($0) } },
            me: { me }
        )
        var names: [String] = []
        for id in peers.keys {
            let handle = PeerHandle(peripheralID: id, rotatingID: Data(count: 16), publicKey: Data(count: 32))
            if let profile = try await resolver.resolve(peer: handle) {
                names.append(profile.firstName)
            }
        }
        XCTAssertEqual(names, ["Sam"])

        let unknown = PeerHandle(peripheralID: UUID(), rotatingID: Data(count: 16), publicKey: Data(count: 32))
        let missing = try await resolver.resolve(peer: unknown)
        XCTAssertNil(missing)
    }
}
