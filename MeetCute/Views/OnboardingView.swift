import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var firstName = ""
    @State private var gender: Gender = .woman
    @State private var interestedIn: Set<Gender> = []
    @State private var bio = ""
    @State private var isAdult = false

    private var canContinue: Bool {
        isAdult && ProfileFields.isValid(firstName: firstName, interestedIn: interestedIn, bio: bio)
    }

    var body: some View {
        NavigationStack {
            Form {
                ProfileFields(firstName: $firstName, gender: $gender, interestedIn: $interestedIn, bio: $bio)

                Section {
                    Toggle("I am 18 or older", isOn: $isAdult)
                }

                Section {
                    Button("Continue") {
                        model.saveProfile(Profile(firstName: firstName, gender: gender, interestedIn: interestedIn, bio: bio))
                    }
                    .disabled(!canContinue)
                } footer: {
                    Text("Your profile is saved on this phone only.")
                }
            }
            .navigationTitle("Welcome to MeetCute")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
