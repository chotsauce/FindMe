import Foundation

/// A nearby phone as Bluetooth sees it.
struct PeerHandle: Equatable {
    let peripheralID: UUID
    let rotatingID: Data
    /// The peer's session public key, read together with its rotating ID.
    let publicKey: Data
}

/// Turns a nearby phone into a profile, or nil if that person must not be shown.
/// The views only ever see what a resolver returns, so a server-backed resolver
/// (send the rotating ID, get back first name and gender for compatible people)
/// can replace `LocalResolver` without touching them.
protocol ProfileResolver {
    func resolve(peer: PeerHandle) async throws -> Profile?
}

/// Prototype shortcut: the other phone's profile is read straight off its
/// Profile characteristic and the two-way filter runs on this phone.
final class LocalResolver: ProfileResolver {
    private let profileData: (UUID) -> Data?
    private let me: () -> Profile?

    /// Both closures are called on the main thread.
    init(profileData: @escaping (UUID) -> Data?, me: @escaping () -> Profile?) {
        self.profileData = profileData
        self.me = me
    }

    func resolve(peer: PeerHandle) async throws -> Profile? {
        await MainActor.run { () -> Profile? in
            guard let me = self.me(),
                  let data = self.profileData(peer.peripheralID),
                  let them = (try? JSONDecoder().decode(Profile.self, from: data))?.sanitized(),
                  isCompatible(me, them)
            else { return nil }
            return them
        }
    }
}
