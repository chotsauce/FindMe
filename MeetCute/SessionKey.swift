import CryptoKit
import Foundation

/// Exists only while the toggle is on. Never written to disk.
struct Session {
    let key: SymmetricKey
    /// Identifies this phone for the session. Other phones encrypt messages to
    /// its public half, and it proves who a message came from.
    let agreementKey = Curve25519.KeyAgreement.PrivateKey()
    let startedAt: Date
    let expiresAt: Date

    init(duration: TimeInterval, now: Date = Date()) {
        key = SymmetricKey(size: .bits256)
        startedAt = now
        expiresAt = now.addingTimeInterval(duration)
    }
}

extension Session {
    var publicKey: Data {
        agreementKey.publicKey.rawRepresentation
    }
}

enum RotatingID {
    static let length = 16
    static let standardWindow: TimeInterval = 600
    static let debugWindow: TimeInterval = 60

    static func windowNumber(at date: Date, windowLength: TimeInterval) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970) / windowLength)
    }

    /// First 16 bytes of HMAC-SHA256(key, windowNumber as 8 big-endian bytes).
    static func id(key: SymmetricKey, window: UInt64) -> Data {
        var bigEndian = window.bigEndian
        let message = Data(bytes: &bigEndian, count: MemoryLayout<UInt64>.size)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return Data(mac).prefix(length)
    }

    static func secondsUntilNextWindow(at date: Date, windowLength: TimeInterval) -> Int {
        let elapsed = max(0, date.timeIntervalSince1970).truncatingRemainder(dividingBy: windowLength)
        return Int((windowLength - elapsed).rounded(.up))
    }
}

extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
