import SwiftUI

struct PersonSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let personID: UUID

    var body: some View {
        VStack(spacing: 20) {
            if let person = model.person(personID) {
                Text(person.firstName)
                    .font(.largeTitle.weight(.bold))
                Text(model.purpose == .dating ? "\(person.gender.label) · \(person.distanceLabel.rawValue)" : person.distanceLabel.rawValue)
                    .foregroundStyle(.secondary)

                let wave = model.waves[personID]
                if let wave, wave.direction == .sent {
                    Label("Waved. If they wave back you can swap bios, swap selfies or meet.", systemImage: "hand.wave")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if let wave, wave.state == .pending {
                    Text("\(person.firstName) waved at you")
                        .foregroundStyle(.secondary)
                    Button {
                        model.waveBack(to: personID)
                    } label: {
                        Label("Wave back", systemImage: "hand.wave.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button {
                        model.sendWave(to: personID)
                    } label: {
                        Label("Wave", systemImage: "hand.wave.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            } else {
                Text("No longer nearby")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 32) {
                if model.person(personID) != nil {
                    Button("Block", role: .destructive) {
                        model.block(personID)
                        dismiss()
                    }
                }
                Button("Close") {
                    dismiss()
                }
            }
        }
        .padding(24)
    }
}
