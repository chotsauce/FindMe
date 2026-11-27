import SwiftUI

/// The advice shown before a first meet and kept in Settings.
struct SafetyTips: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RulePoint(icon: "building.2", title: "Meet where other people are",
                      detail: "Stay in a public place. Do not go somewhere private with someone you have just met.")
            RulePoint(icon: "person.2", title: "Tell someone",
                      detail: "Let a friend know who you are meeting and where.")
            RulePoint(icon: "hand.raised", title: "You can stop at any time",
                      detail: "End, Leave and Block work instantly and need no explanation.")
            RulePoint(icon: "questionmark.circle", title: "Nobody here has been checked",
                      detail: "MeetCute does not verify identity, age or background. A selfie shows a face, not who someone is.")
            RulePoint(icon: "phone", title: "If you feel unsafe",
                      detail: "Leave, go to staff or other people, and call your local emergency number.")
        }
    }
}

/// Shown once, before the first time someone asks or agrees to meet.
struct SafetySheet: View {
    @Environment(\.dismiss) private var dismiss
    let onContinue: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Before you meet")
                        .font(.largeTitle.weight(.bold))
                    SafetyTips()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onContinue()
                    dismiss()
                } label: {
                    Text("I understand, continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .controlSize(.large)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(.regularMaterial)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct SafetyPage: View {
    var body: some View {
        ScrollView {
            SafetyTips()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .navigationTitle("Staying safe")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Renders one of the draft legal documents: "# " title, "## " headings, "- " bullets.
struct LegalDocumentView: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { item in
                    block(item.element.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func block(_ paragraph: String) -> some View {
        if paragraph.hasPrefix("## ") {
            Text(String(paragraph.dropFirst(3)))
                .font(.headline)
                .padding(.top, 8)
        } else if paragraph.hasPrefix("# ") {
            Text(String(paragraph.dropFirst(2)))
                .font(.title.weight(.bold))
        } else if paragraph.hasPrefix("DRAFT") {
            Text(paragraph)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
        } else if !paragraph.isEmpty {
            Text(paragraph)
                .font(.subheadline)
        }
    }
}
