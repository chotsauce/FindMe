import Foundation

enum Gender: String, Codable, CaseIterable, Identifiable, Hashable {
    case woman
    case man
    case nonbinary

    var id: String { rawValue }

    var label: String {
        switch self {
        case .woman: return "Woman"
        case .man: return "Man"
        case .nonbinary: return "Non-binary"
        }
    }

    var pluralLabel: String {
        switch self {
        case .woman: return "Women"
        case .man: return "Men"
        case .nonbinary: return "Non-binary people"
        }
    }
}

struct Profile: Codable, Equatable {
    var firstName: String
    var gender: Gender
    var interestedIn: Set<Gender>

    static let maxNameLength = 30

    /// Trims and length-limits the name. Returns nil if the profile is unusable.
    /// Applied to our own profile on save and to every profile read from another phone.
    func sanitized() -> Profile? {
        let name = String(firstName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Profile.maxNameLength))
        guard !name.isEmpty, !interestedIn.isEmpty else { return nil }
        return Profile(firstName: name, gender: gender, interestedIn: interestedIn)
    }
}

/// Two-way filter: each person must be interested in the other's gender.
func isCompatible(_ me: Profile, _ them: Profile) -> Bool {
    me.interestedIn.contains(them.gender) && them.interestedIn.contains(me.gender)
}

/// Stores the user's own profile on the device.
enum ProfileStore {
    private static let key = "profile"

    static func load(from defaults: UserDefaults = .standard) -> Profile? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Profile.self, from: data)
    }

    static func save(_ profile: Profile, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        defaults.set(data, forKey: key)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
