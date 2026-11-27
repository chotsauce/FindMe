import CryptoKit
import XCTest
@testable import MeetCute

final class CompatibilityTests: XCTestCase {
    private func profile(_ gender: Gender, _ interestedIn: Set<Gender>) -> Profile {
        Profile(firstName: "Test", gender: gender, interestedIn: interestedIn)
    }

    func testMutualInterestIsCompatible() {
        XCTAssertTrue(isCompatible(profile(.woman, [.man]), profile(.man, [.woman])))
        XCTAssertTrue(isCompatible(profile(.woman, [.woman, .nonbinary]), profile(.nonbinary, [.woman, .man])))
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

    func testProfileSurvivesJSONRoundTrip() throws {
        let original = profile(.nonbinary, [.woman, .man])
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
        let message = HandshakeMessage(type: .uwbToken, from: Data(repeating: 1, count: 16), token: Data(repeating: 9, count: 400))
        let data = try XCTUnwrap(message.encoded())
        XCTAssertEqual(HandshakeMessage.decode(data), message)

        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "uwbToken")
    }

    func testUnknownTypeIsRejected() {
        let data = Data(#"{"type":"poke","from":"AAAA"}"#.utf8)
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
        XCTAssertEqual(chunks.count, 59)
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
        XCTAssertNil(reassembler.accept(Data([1, 2]), from: sender))
        XCTAssertNil(reassembler.accept(Data([1, 5, 2, 0xFF]), from: sender))
        XCTAssertNil(reassembler.accept(Data([1, 0, 0, 0xFF]), from: sender))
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
            let handle = PeerHandle(peripheralID: id, rotatingID: Data(count: 16))
            if let profile = try await resolver.resolve(peer: handle) {
                names.append(profile.firstName)
            }
        }
        XCTAssertEqual(names, ["Sam"])

        let unknown = PeerHandle(peripheralID: UUID(), rotatingID: Data(count: 16))
        let missing = try await resolver.resolve(peer: unknown)
        XCTAssertNil(missing)
    }
}
