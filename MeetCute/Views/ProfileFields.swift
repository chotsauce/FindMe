import SwiftUI

/// The three profile inputs, shared by onboarding and profile editing.
struct ProfileFields: View {
    @Binding var firstName: String
    @Binding var gender: Gender
    @Binding var interestedIn: Set<Gender>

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
    }

    static func isValid(firstName: String, interestedIn: Set<Gender>) -> Bool {
        !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !interestedIn.isEmpty
    }
}
