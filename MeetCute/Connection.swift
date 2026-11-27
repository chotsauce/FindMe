import Foundation

/// One two-sided agreement (swap bios, swap selfies, meet). Either person can
/// ask; it only happens when the other accepts. "Not now" sends nothing, so the
/// asker cannot tell it from no answer, and the request lapses after two minutes.
struct Exchange: Equatable {
    enum Phase: Equatable {
        case idle
        case requestedByMe
        case requestedByThem
        case agreed
    }

    /// What the caller must do after a state change.
    enum Outcome: Equatable {
        case nothing
        /// Send the request message.
        case sendRequest
        /// Both sides now agree; send the accept message.
        case agreedSendAccept
        /// Both sides now agree; nothing to send.
        case agreed
    }

    static let timeout: TimeInterval = 120

    private(set) var phase: Phase = .idle
    private(set) var since = Date()

    mutating func localRequest(now: Date = Date()) -> Outcome {
        switch phase {
        case .idle:
            set(.requestedByMe, now)
            return .sendRequest
        case .requestedByThem:
            set(.agreed, now)
            return .agreedSendAccept
        case .requestedByMe, .agreed:
            return .nothing
        }
    }

    /// "Not now". Silent.
    mutating func localDecline(now: Date = Date()) {
        if phase == .requestedByThem {
            set(.idle, now)
        }
    }

    mutating func remoteRequest(now: Date = Date()) -> Outcome {
        switch phase {
        case .idle:
            set(.requestedByThem, now)
            return .nothing
        case .requestedByMe:
            // Both asked at once.
            set(.agreed, now)
            return .agreedSendAccept
        case .requestedByThem, .agreed:
            return .nothing
        }
    }

    mutating func remoteAccept(now: Date = Date()) -> Outcome {
        guard phase == .requestedByMe else { return .nothing }
        set(.agreed, now)
        return .agreed
    }

    mutating func expire(now: Date = Date()) {
        guard phase == .requestedByMe || phase == .requestedByThem else { return }
        if now.timeIntervalSince(since) >= Exchange.timeout {
            set(.idle, now)
        }
    }

    private mutating func set(_ newPhase: Phase, _ now: Date) {
        phase = newPhase
        since = now
    }
}

/// The stage after a mutual wave and before (or instead of) finding. Memory only.
struct Connection: Equatable {
    static let selfieViewSeconds = 10
    static let maxSelfieBytes = 60_000

    let peerID: UUID
    let firstName: String

    var bio = Exchange()
    var photo = Exchange()
    var meet = Exchange()

    var theirBio: String?

    /// Our selfie has been handed to Bluetooth (it is not kept after that).
    var mySelfieSent = false
    /// 0...1 while our selfie is being sent.
    var selfieProgress: Double?
    /// Their selfie. Held in memory until viewed once, never written to disk.
    var theirSelfie: Data?
    var selfieViewed = false

    /// Symmetric: their selfie can only be opened once ours has gone out.
    var canViewSelfie: Bool {
        photo.phase == .agreed && mySelfieSent && selfieProgress == nil && theirSelfie != nil && !selfieViewed
    }

    var needsMySelfie: Bool {
        photo.phase == .agreed && !mySelfieSent
    }
}
