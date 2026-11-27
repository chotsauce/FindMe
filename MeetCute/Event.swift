import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import SwiftUI

/// A hosted gathering. Phones in the same event only see each other: the
/// Bluetooth service they advertise and scan for is derived from the event
/// code, so everyone else is invisible to them at the radio level.
struct Event: Codable, Equatable {
    /// Seven characters: the first says what the event is for, six are random.
    let code: String
    var name: String

    static let codeLength = 7
    /// No 0/O or 1/I, so a code read aloud or off a poster is unambiguous.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let maxNameLength = 40
    private static let qrPrefix = "meetcute-event:"

    var purpose: Purpose {
        code.hasPrefix("P") ? .people : .dating
    }

    /// A new event with a fresh random code.
    init(name: String, purpose: Purpose) {
        let random = (0..<Event.codeLength - 1).map { _ in Event.alphabet.randomElement() ?? "A" }
        code = (purpose == .people ? "P" : "D") + String(random)
        self.name = Event.cleanName(name, code: code)
    }

    /// Join from a typed code. Nil if it is not a valid code.
    init?(typedCode: String, name: String = "") {
        let cleaned = typedCode.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard cleaned.count == Event.codeLength,
              cleaned.hasPrefix("D") || cleaned.hasPrefix("P"),
              cleaned.dropFirst().allSatisfy({ Event.alphabet.contains($0) })
        else { return nil }
        code = cleaned
        self.name = Event.cleanName(name, code: cleaned)
    }

    /// Join from a scanned QR code.
    init?(qrPayload: String) {
        guard qrPayload.hasPrefix(Event.qrPrefix) else { return nil }
        let parts = qrPayload.dropFirst(Event.qrPrefix.count).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first else { return nil }
        self.init(typedCode: String(first), name: parts.count > 1 ? String(parts[1]) : "")
    }

    var qrPayload: String {
        Event.qrPrefix + code + ":" + name
    }

    /// The code with a gap, as shown on screen: "PK7M 2QX".
    var displayCode: String {
        String(code.prefix(4)) + " " + String(code.dropFirst(4))
    }

    /// The Bluetooth service for this event, derived from the code.
    var serviceUUID: UUID {
        let digest = SHA256.hash(data: Data(("MeetCute event v1:" + code).utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private static func cleanName(_ name: String, code: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Event \(code)" : String(trimmed.prefix(maxNameLength))
    }
}

enum QRCode {
    /// A crisp QR image for `text`, or nil if it cannot be made.
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let rendered = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return UIImage(cgImage: rendered)
    }
}
