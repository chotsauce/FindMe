import CryptoKit
import Foundation

/// A message for another phone. It never travels in the clear: it is sealed in
/// a `SecureEnvelope`, which is also what proves who sent it.
struct HandshakeMessage: Codable, Equatable {
    enum Kind: String, Codable {
        case wave
        case waveBack
        // After a mutual wave. A request that is not accepted simply gets no answer.
        case bioRequest
        case bioAccept
        case bio
        case photoRequest
        case photoAccept
        case photo
        case screenshot
        case meetRequest
        case meetAccept
        case leave
        // Finding.
        case uwbToken
        case end
    }

    var type: Kind
    /// Goes up by one with every message a phone sends in a session, so a
    /// recorded message cannot be played back later.
    var seq: UInt64
    /// Archived NIDiscoveryToken. Only on `uwbToken`; nil there means "this phone has no UWB".
    var token: Data? = nil
    /// The sender's bio. Only on `bio`.
    var text: String? = nil
    /// A JPEG selfie. Only on `photo`.
    var photo: Data? = nil

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data) -> HandshakeMessage? {
        try? JSONDecoder().decode(HandshakeMessage.self, from: data)
    }
}

/// Encrypts and authenticates a message between two phones.
///
/// Layout: sender public key (32 bytes) + ChaCha20-Poly1305 box. The box key
/// comes from X25519 between the two session keys, so only the holder of the
/// sender's private key can make a box that opens, and only the recipient can
/// read it. Both public keys are bound in as associated data, which stops a
/// message being bounced back at its sender or redirected to a third phone.
enum SecureEnvelope {
    static let keyLength = 32
    private static let salt = Data("MeetCute handshake v1".utf8)

    static func senderKey(of envelope: Data) -> Data? {
        guard envelope.count > keyLength else { return nil }
        return Data(envelope.prefix(keyLength))
    }

    static func seal(_ plaintext: Data, from me: Curve25519.KeyAgreement.PrivateKey, to recipient: Data) -> Data? {
        let myPublic = me.publicKey.rawRepresentation
        guard let key = sharedKey(me: me, peer: recipient),
              let box = try? ChaChaPoly.seal(plaintext, using: key, authenticating: myPublic + recipient)
        else { return nil }
        return myPublic + box.combined
    }

    /// Returns the plaintext only if the envelope really was sealed for `me` by the sender it names.
    static func open(_ envelope: Data, me: Curve25519.KeyAgreement.PrivateKey) -> Data? {
        let myPublic = me.publicKey.rawRepresentation
        guard let sender = senderKey(of: envelope), sender != myPublic,
              let key = sharedKey(me: me, peer: sender),
              let box = try? ChaChaPoly.SealedBox(combined: Data(envelope.dropFirst(keyLength)))
        else { return nil }
        return try? ChaChaPoly.open(box, using: key, authenticating: sender + myPublic)
    }

    private static func sharedKey(me: Curve25519.KeyAgreement.PrivateKey, peer: Data) -> SymmetricKey? {
        guard let peerKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer),
              let secret = try? me.sharedSecretFromKeyAgreement(with: peerKey)
        else { return nil }
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data(), outputByteCount: 32)
    }
}

/// Every write is framed as [messageID][chunkIndex: 2 bytes][chunkCount: 2 bytes] + body
/// so a message larger than one Bluetooth write can be split and put back together.
enum HandshakeChunker {
    static let headerSize = 5
    static let maxChunks = 2000

    static func split(_ payload: Data, messageID: UInt8, maxChunkSize: Int) -> [Data] {
        let bodySize = max(1, maxChunkSize - headerSize)
        let count = max(1, (payload.count + bodySize - 1) / bodySize)
        guard count <= maxChunks else { return [] }

        var chunks: [Data] = []
        for index in 0..<count {
            let start = payload.startIndex + index * bodySize
            let end = min(start + bodySize, payload.endIndex)
            var chunk = Data([messageID, UInt8(index >> 8), UInt8(index & 0xFF), UInt8(count >> 8), UInt8(count & 0xFF)])
            if start < end {
                chunk.append(payload.subdata(in: start..<end))
            }
            chunks.append(chunk)
        }
        return chunks
    }
}

final class HandshakeReassembler {
    private struct Key: Hashable {
        let sender: UUID
        let messageID: UInt8
    }

    private struct Partial {
        var count: Int
        var parts: [Int: Data]
        var updatedAt: Date
    }

    private var partials: [Key: Partial] = [:]
    private let maxAge: TimeInterval = 30

    /// Feed one received chunk. Returns the whole payload once every chunk has arrived.
    func accept(_ chunk: Data, from sender: UUID, now: Date = Date()) -> Data? {
        partials = partials.filter { now.timeIntervalSince($0.value.updatedAt) < maxAge }

        let bytes = [UInt8](chunk)
        guard bytes.count >= HandshakeChunker.headerSize else { return nil }
        let messageID = bytes[0]
        let index = Int(bytes[1]) << 8 | Int(bytes[2])
        let count = Int(bytes[3]) << 8 | Int(bytes[4])
        guard count >= 1, count <= HandshakeChunker.maxChunks, index < count else { return nil }
        let body = Data(bytes[HandshakeChunker.headerSize...])

        if count == 1 { return body }

        let key = Key(sender: sender, messageID: messageID)
        var partial = partials[key] ?? Partial(count: count, parts: [:], updatedAt: now)
        if partial.count != count {
            partial = Partial(count: count, parts: [:], updatedAt: now)
        }
        partial.parts[index] = body
        partial.updatedAt = now

        guard partial.parts.count == count else {
            partials[key] = partial
            return nil
        }
        partials[key] = nil
        var payload = Data()
        for i in 0..<count {
            payload.append(partial.parts[i] ?? Data())
        }
        return payload
    }

    func reset() {
        partials.removeAll()
    }
}
