import SwiftUI

/// The three profile inputs, shared by onboarding and profile editing.
struct ProfileFields: View {
    @Binding var firstName: String
    @Binding var gender: Gender
    @Binding var interestedIn: Set<Gender>
    @Binding var bio: String

    var body: some View {
        Section("First name") {
            TextField("First name", text: $firstName)
                .textContentType(.givenName)
                .autocorrectionDisabled()
        }

        Section("I am") {
            Picker("Gender", selection: $gender) {
                ForEach(Gender.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }

        Section {
            ForEach(Gender.allCases) { option in
                Button {
                    if interestedIn.contains(option) {
                        interestedIn.remove(option)
                    } else {
                        interestedIn.insert(option)
                    }
                } label: {
                    HStack {
                        Text(option.pluralLabel)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if interestedIn.contains(option) {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } header: {
            Text("Interested in")
        } footer: {
            Text("Pick one or more. Used only to decide who you see and who sees you. It is never shown to anyone.")
        }

        Section {
            TextField("What you do, where you are from, what you are into", text: $bio, axis: .vertical)
                .lineLimit(3...6)
                .onChange(of: bio) { _, newValue in
                    if newValue.count > Profile.maxBioLength {
                        bio = String(newValue.prefix(Profile.maxBioLength))
                    }
                }
        } header: {
            Text("Short bio")
        } footer: {
            Text("\(bio.count)/\(Profile.maxBioLength). The things you would tell someone in the first minute. Nobody nearby can see it: it is sent to one person only after you both agree to swap bios.")
        }
    }

    static func isValid(firstName: String, interestedIn: Set<Gender>, bio: String) -> Bool {
        !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !interestedIn.isEmpty
            && !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
