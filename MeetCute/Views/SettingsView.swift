import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section {
                Label("Prototype. Do not distribute.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } footer: {
                Text("While your toggle is on, this build lets any nearby Bluetooth device read your first name, gender and who you are interested in (not your bio). Use it only on your own test phones.")
            }

            Section("Profile") {
                if let profile = model.profile {
                    NavigationLink {
                        EditProfileView(profile: profile)
                    } label: {
                        LabeledContent("Edit profile", value: profile.firstName)
                    }
                }
            }

            Section {
                NavigationLink("Debug panel") {
                    DebugPanelView(bluetooth: model.bluetooth, finder: model.finder)
                }
            }

            Section {
                Button("Reset everything", role: .destructive) {
                    confirmingReset = true
                }
            } footer: {
                Text("Turns the toggle off and deletes your profile and debug settings from this phone.")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your profile and start again?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset everything", role: .destructive) {
                model.resetEverything()
            }
        }
    }
}

struct EditProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var firstName: String
    @State private var gender: Gender
    @State private var interestedIn: Set<Gender>
    @State private var bio: String

    init(profile: Profile) {
        _firstName = State(initialValue: profile.firstName)
        _gender = State(initialValue: profile.gender)
        _interestedIn = State(initialValue: profile.interestedIn)
        _bio = State(initialValue: profile.bio)
    }

    var body: some View {
        Form {
            ProfileFields(firstName: $firstName, gender: $gender, interestedIn: $interestedIn, bio: $bio)

            Section {
                Button("Save") {
                    model.saveProfile(Profile(firstName: firstName, gender: gender, interestedIn: interestedIn, bio: bio))
                    dismiss()
                }
                .disabled(!ProfileFields.isValid(firstName: firstName, interestedIn: interestedIn, bio: bio))
            } footer: {
                Text("Changing your name, gender or who you are interested in turns your toggle off.")
            }
        }
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
    }
}
