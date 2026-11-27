import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmingReset = false
    @State private var notificationsBlocked = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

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
                Toggle("Notifications", isOn: $model.notificationsEnabled)
                if notificationsBlocked, model.notificationsEnabled {
                    Label("Notifications are turned off for MeetCute in iPhone Settings.", systemImage: "bell.slash")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("While your toggle is on and your phone is put away, you are told when someone compatible is nearby, waves, or answers you.")
            }

            Section {
                NavigationLink("How it works") {
                    HowItWorksView()
                }
                NavigationLink("Staying safe") {
                    SafetyPage()
                }
            }

            Section {
                NavigationLink("Terms of Service") {
                    LegalDocumentView(title: "Terms of Service", text: LegalText.terms)
                }
                NavigationLink("Privacy Policy") {
                    LegalDocumentView(title: "Privacy Policy", text: LegalText.privacy)
                }
            } footer: {
                Text("Both are drafts that have not been reviewed by a lawyer.")
            }

            Section {
                Button("Open iPhone Settings for MeetCute") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            } footer: {
                Text("Bluetooth, notifications, camera and Nearby Interaction permissions are changed there.")
            }

            #if DEBUG
            // Test builds only: the log shows message traffic that users should not see.
            Section {
                NavigationLink("Debug panel") {
                    DebugPanelView(bluetooth: model.bluetooth, finder: model.finder)
                }
            }
            #endif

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
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Re-check on return from iPhone Settings.
            if phase == .active {
                model.notifier.checkBlocked { notificationsBlocked = $0 }
            }
        }
        .onChange(of: model.notificationsEnabled) { _, _ in
            model.notifier.checkBlocked { notificationsBlocked = $0 }
        }
        .confirmationDialog("Delete your profile and start again?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset everything", role: .destructive) {
                model.resetEverything()
            }
        }
    }
}

/// The onboarding explanation, available again from Settings.
struct HowItWorksView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HowItWorksSteps()
                Divider()
                Text("How this stays comfortable")
                    .font(.title3.weight(.bold))
                GroundRules()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .navigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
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
                    let purpose = model.profile?.purpose ?? .dating
                    model.saveProfile(Profile(firstName: firstName, gender: gender, interestedIn: interestedIn, bio: bio, purpose: purpose))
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
