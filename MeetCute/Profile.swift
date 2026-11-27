import Foundation

enum Gender: String, Codable, CaseIterable, Identifiable, Hashable {
    case woman
    case man

    var id: String { rawValue }

    var label: String {
        switch self {
        case .woman: return "Woman"
        case .man: return "Man"
        }
    }

    var pluralLabel: String {
        switch self {
        case .woman: return "Women"
        case .man: return "Men"
        }
    }
}

/// Why someone has their toggle on. People only see others with the same purpose.
enum Purpose: String, Codable, CaseIterable, Identifiable, Hashable {
    case dating
    case people

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dating: return "Dating"
        case .people: return "Meeting people"
        }
    }
}

struct Profile: Codable, Equatable {
    var firstName: String
    var gender: Gender
    var interestedIn: Set<Gender>
    /// Never broadcast. Sent to one person only after both agree to swap bios.
    var bio: String = ""
    /// Dating applies the two-way gender filter. Meeting people shows everyone with the same purpose.
    var purpose: Purpose = .dating

    enum CodingKeys: String, CodingKey {
        case firstName, gender, interestedIn, bio, purpose
    }

    static let maxNameLength = 30
    static let maxBioLength = 200

    /// Trims and length-limits the name. Returns nil if the profile is unusable.
    /// Applied to our own profile on save and to every profile read from another phone.
    func sanitized() -> Profile? {
        let name = String(firstName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Profile.maxNameLength))
        guard !name.isEmpty, !interestedIn.isEmpty else { return nil }
        return Profile(firstName: name, gender: gender, interestedIn: interestedIn, bio: Profile.cleanBio(bio), purpose: purpose)
    }

    static func cleanBio(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxBioLength))
    }

    /// What the Profile characteristic serves to nearby phones: everything except the bio.
    var publicCopy: Profile {
        Profile(firstName: firstName, gender: gender, interestedIn: interestedIn, bio: "", purpose: purpose)
    }
}

extension Profile {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        firstName = try container.decode(String.self, forKey: .firstName)
        gender = try container.decode(Gender.self, forKey: .gender)
        interestedIn = try container.decode(Set<Gender>.self, forKey: .interestedIn)
        bio = try container.decodeIfPresent(String.self, forKey: .bio) ?? ""
        purpose = try container.decodeIfPresent(Purpose.self, forKey: .purpose) ?? .dating
    }
}

/// Both must be there for the same purpose. For dating, each person must also
/// be interested in the other's gender.
func isCompatible(_ me: Profile, _ them: Profile) -> Bool {
    guard me.purpose == them.purpose else { return false }
    if me.purpose == .people { return true }
    return me.interestedIn.contains(them.gender) && them.interestedIn.contains(me.gender)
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
