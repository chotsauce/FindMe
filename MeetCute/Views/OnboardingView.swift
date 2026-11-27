import SwiftUI

/// First launch: one question per screen, ending with the permission primer.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel

    enum Step: Int {
        case welcome, how, name, about, bio, rules, permissions

        /// Position in the five profile steps, or nil for the two intro screens.
        var progress: Int? {
            rawValue >= Step.name.rawValue ? rawValue - Step.name.rawValue + 1 : nil
        }
    }

    @State private var step: Step = .welcome
    @State private var firstName = ""
    @State private var gender: Gender?
    @State private var interestedIn: Set<Gender> = []
    @State private var bio = ""
    @State private var isAdult = false
    @State private var finishing = false
    @State private var showingTerms = false
    @State private var showingPrivacy = false
    @FocusState private var typing: Bool

    private var trimmedName: String {
        firstName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            switch step {
            case .welcome: welcome
            case .how: howItWorks
            case .name: nameStep
            case .about: aboutStep
            case .bio: bioStep
            case .rules: rulesStep
            case .permissions: permissionsStep
            }
        }
        .animation(.default, value: step)
        .onAppear(perform: applyScreenshotScene)
    }

    private func go(_ next: Step) {
        typing = false
        step = next
    }

    private func back() {
        if let previous = Step(rawValue: step.rawValue - 1) {
            go(previous)
        }
    }

    // MARK: - Screens

    private var welcome: some View {
        OnboardingPage(progress: nil, onBack: nil) {
            VStack(alignment: .leading, spacing: 0) {
                Text("MeetCute")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                WelcomeGraphic()
                    .frame(maxWidth: .infinity)
                    .frame(height: 300)
                    .padding(.vertical, 24)
                    .accessibilityHidden(true)
                Text("Meet someone who is actually here.")
                    .font(.system(size: 38, weight: .bold))
                Text("No swiping, no feed. When you are out and open to it, MeetCute tells you who nearby feels the same. You choose what to share, and a no is always silent.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.top, 14)
            }
        } footer: {
            PrimaryButton(title: "Get started") { go(.how) }
            Text("Takes about a minute. No account, no email.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var howItWorks: some View {
        OnboardingPage(progress: nil, onBack: back) {
            VStack(alignment: .leading, spacing: 26) {
                StepTitle("How it works")
                HowItWorksSteps()
            }
        } footer: {
            PrimaryButton(title: "Set up my profile") { go(.name) }
        }
    }

    private var nameStep: some View {
        OnboardingPage(progress: step.progress, onBack: back) {
            VStack(alignment: .leading, spacing: 12) {
                StepTitle("What is your first name?")
                Text("It is the only thing people nearby see before you both wave.")
                    .foregroundStyle(.secondary)
                TextField("First name", text: $firstName)
                    .font(.title2.weight(.medium))
                    .textContentType(.givenName)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .submitLabel(.continue)
                    .onSubmit { if !trimmedName.isEmpty { go(.about) } }
                    .padding(18)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 2))
                    .padding(.top, 20)
            }
        } footer: {
            PrimaryButton(title: "Continue") { go(.about) }
                .disabled(trimmedName.isEmpty)
        }
    }

    private var aboutStep: some View {
        OnboardingPage(progress: step.progress, onBack: back) {
            VStack(alignment: .leading, spacing: 18) {
                StepTitle("I am a")
                HStack(spacing: 12) {
                    ForEach(Gender.allCases) { option in
                        ChoiceButton(title: option.label, selected: gender == option) {
                            gender = option
                        }
                    }
                }
                StepTitle("looking for")
                    .padding(.top, 22)
                HStack(spacing: 12) {
                    ForEach(Gender.allCases) { option in
                        ChoiceButton(title: option.pluralLabel, selected: interestedIn.contains(option)) {
                            if interestedIn.contains(option) {
                                interestedIn.remove(option)
                            } else {
                                interestedIn.insert(option)
                            }
                        }
                    }
                }
                Text("Pick one or both.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            PrivacyNote(icon: "eye.slash",
                        text: "Who you are looking for is never shown to anyone. It only decides who appears on your list, and whose list you appear on.")
            PrimaryButton(title: "Continue") { go(.bio) }
                .disabled(gender == nil || interestedIn.isEmpty)
        }
    }

    private var bioStep: some View {
        OnboardingPage(progress: step.progress, onBack: back) {
            VStack(alignment: .leading, spacing: 12) {
                StepTitle("What would you tell someone in the first minute?")
                Text("Keep it short. A couple of sentences is plenty.")
                    .foregroundStyle(.secondary)
                TextField("What you do, where you are from, what you are into", text: $bio, axis: .vertical)
                    .lineLimit(4...7)
                    .focused($typing)
                    .onChange(of: bio) { _, newValue in
                        if newValue.count > Profile.maxBioLength {
                            bio = String(newValue.prefix(Profile.maxBioLength))
                        }
                    }
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 2))
                    .padding(.top, 12)
                Text("\(bio.count) / \(Profile.maxBioLength)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                Text("Stuck? Try one of these")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        PromptChip(title: "What I do") { addStarter("I work as ") }
                        PromptChip(title: "Where I am from") { addStarter("I am from ") }
                    }
                    HStack(spacing: 8) {
                        PromptChip(title: "What I am into") { addStarter("I am into ") }
                        PromptChip(title: "Why I am out today") { addStarter("Out today because ") }
                    }
                }
            }
        } footer: {
            PrivacyNote(icon: "lock",
                        text: "Nobody nearby can read this. It goes to one person, only after you have both waved and both agreed to swap bios.")
            PrimaryButton(title: "Continue") { go(.rules) }
                .disabled(bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var rulesStep: some View {
        OnboardingPage(progress: step.progress, onBack: back) {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle("How this stays comfortable")
                GroundRules()
            }
        } footer: {
            HStack(spacing: 24) {
                Button("Read the Terms") { showingTerms = true }
                Button("Read the Privacy Policy") { showingPrivacy = true }
            }
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 44)
            .sheet(isPresented: $showingTerms) {
                NavigationStack {
                    LegalDocumentView(title: "Terms of Service", text: LegalText.terms)
                }
            }
            .sheet(isPresented: $showingPrivacy) {
                NavigationStack {
                    LegalDocumentView(title: "Privacy Policy", text: LegalText.privacy)
                }
            }
            Toggle("I am 18 or older and I agree to the Terms and Privacy Policy", isOn: $isAdult)
                .font(.subheadline.weight(.semibold))
                .padding(16)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            PrimaryButton(title: "I agree, continue") { go(.permissions) }
                .disabled(!isAdult)
        }
    }

    private var permissionsStep: some View {
        OnboardingPage(progress: step.progress, onBack: back) {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle("Two permissions to start")
                RulePoint(icon: "antenna.radiowaves.left.and.right", title: "Bluetooth",
                          detail: "How your phone notices other people nearby who have their toggle on. MeetCute does not use GPS and never knows where you are.")
                RulePoint(icon: "bell", title: "Notifications",
                          detail: "So you can put your phone away. You are told when someone compatible is nearby, waves, or answers you.")

                VStack(alignment: .leading, spacing: 14) {
                    Text("Asked later, only if you get that far")
                        .font(.footnote.weight(.semibold))
                    Label("Nearby Interaction, to point you to someone once you have both agreed to meet.",
                          systemImage: "location.north.line")
                    Label("Camera, if you both agree to swap live selfies, and on newer iPhones to work out which way to walk when you meet.", systemImage: "camera")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
        } footer: {
            PrimaryButton(title: "Allow Bluetooth and notifications") { finish(askPermissions: true) }
                .disabled(finishing)
            Button("Not now") { finish(askPermissions: false) }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(finishing)
        }
    }

    // MARK: - Actions

    private func addStarter(_ starter: String) {
        let current = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined = current.isEmpty ? starter : current + " " + starter
        guard joined.count <= Profile.maxBioLength else { return }
        bio = joined
        typing = true
    }

    private func finish(askPermissions: Bool) {
        guard let gender else { return }
        let profile = Profile(firstName: firstName, gender: gender, interestedIn: interestedIn, bio: bio)
        model.acceptTerms()
        guard askPermissions else {
            model.saveProfile(profile)
            return
        }
        finishing = true
        model.requestStartupPermissions {
            model.saveProfile(profile)
        }
    }

    /// `-screenshot onboarding-<step>` opens that step with sample answers.
    private func applyScreenshotScene() {
        guard let scene = model.screenshotScene, scene.hasPrefix("onboarding-") else { return }
        firstName = "Alex"
        gender = .woman
        interestedIn = [.man]
        bio = AppModel.demoBios[0]
        isAdult = true
        switch scene {
        case "onboarding-how": step = .how
        case "onboarding-name": step = .name
        case "onboarding-about": step = .about
        case "onboarding-bio": step = .bio
        case "onboarding-rules": step = .rules
        case "onboarding-permissions": step = .permissions
        default: break
        }
    }
}

// MARK: - Building blocks

private struct OnboardingPage<Content: View, Footer: View>: View {
    let progress: Int?
    let onBack: (() -> Void)?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44, alignment: .leading)
                    }
                    .foregroundStyle(Color.primary)
                    .accessibilityLabel("Back")
                }
                if let progress {
                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { index in
                            Capsule()
                                .fill(index <= progress ? Color.accentColor : Color(.systemGray5))
                                .frame(height: 4)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Step \(progress) of 5")
                }
            }
            .frame(height: 44)

            ScrollView {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)

            VStack(spacing: 12) {
                footer()
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}

private struct StepTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 32, weight: .bold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large)
    }
}

private struct ChoiceButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.title3.weight(selected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .background(selected ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(selected ? Color.accentColor : Color(.systemGray3), lineWidth: 2))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PromptChip: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .overlay(Capsule().strokeBorder(Color(.systemGray3), lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct NumberedPoint: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct RulePoint: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The four steps, shared by onboarding and the recap in Settings.
struct HowItWorksSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            NumberedPoint(number: 1, title: "Turn it on when you are out",
                          detail: "You are only visible while your toggle is on. It turns itself off after two hours.")
            NumberedPoint(number: 2, title: "See first names nearby",
                          detail: "Only people you are looking for, who are also looking for someone like you.")
            NumberedPoint(number: 3, title: "Wave",
                          detail: "If they wave back, you are connected. If they do not, nobody is told anything.")
            NumberedPoint(number: 4, title: "Share as much as you like, then meet",
                          detail: "Swap bios, swap a live selfie, or skip both and see each other for the first time in person.")
        }
    }
}

struct GroundRules: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RulePoint(icon: "speaker.slash", title: "\"Not now\" is always silent",
                      detail: "Nobody is told when you pass on a wave or a request. It just looks like no answer.")
            RulePoint(icon: "arrow.left.arrow.right", title: "You share in step",
                      detail: "Bios and selfies only swap when you both agree, and both go at the same moment.")
            RulePoint(icon: "camera", title: "Selfies are live and they vanish",
                      detail: "Taken on the spot, shown once for ten seconds, and never saved by MeetCute. You are told if a screenshot is taken.")
            RulePoint(icon: "clock", title: "You are only visible when you choose",
                      detail: "Off by default, and it switches itself off after two hours.")
        }
    }
}

private struct PrivacyNote: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .accessibilityHidden(true)
            Text(text)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Two people, each with a signal ring, overlapping.
private struct WelcomeGraphic: View {
    private let other = Color(red: 0.184, green: 0.286, blue: 0.722)

    var body: some View {
        ZStack {
            person(color: Color.accentColor).offset(x: -40)
            person(color: other).offset(x: 40)
        }
    }

    private func person(color: Color) -> some View {
        ZStack {
            Circle().strokeBorder(color.opacity(0.25), lineWidth: 2).frame(width: 192, height: 192)
            Circle().strokeBorder(color.opacity(0.45), lineWidth: 2).frame(width: 124, height: 124)
            Circle().fill(color).frame(width: 28, height: 28)
        }
    }
}
