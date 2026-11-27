import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected: SelectedPerson?
    @State private var showingSettings = false
    @State private var showingDebug = false
    @State private var showingJoin = false
    @State private var showingHost = false
    @State private var showingEventQR = false

    private struct SelectedPerson: Identifiable {
        let id: UUID
    }

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { model.isOpen }, set: { model.setOpen($0) })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Open to a meet cute")
                            .font(.title3.weight(.semibold))
                        if let expiresAt = model.expiresAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text("Turns off in \(HomeView.remaining(until: expiresAt, from: context.date))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        } else {
                            Text("Off. Nobody can see you.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 8)

                if model.isOpen, model.demoMode {
                    Label("Demo mode: these people are fake.", systemImage: "theatermasks")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let problem = model.bluetoothProblem, model.isOpen {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if let notice = model.notice {
                    Label(notice, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            eventSection

            if !model.isOpen {
                Section {
                    Label("Turns itself off after two hours.", systemImage: "clock")
                    Label("People nearby see \"\(model.profile?.firstName ?? "")\" and nothing else.", systemImage: "person")
                    Label("You can pocket your phone. You get a notification if someone waves.", systemImage: "bell")
                } header: {
                    Text("When it is on")
                }
                .font(.subheadline)
            }

            if model.isOpen {
                Section("Nearby") {
                    if model.people.isEmpty {
                        Text("Nobody compatible in range yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.people) { person in
                        Button {
                            selected = SelectedPerson(id: person.id)
                        } label: {
                            PersonRow(person: person, wave: model.waves[person.id], showGender: model.purpose == .dating)
                        }
                    }
                }
            }
        }
        .navigationTitle("MeetCute")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
        }
        .sheet(item: $selected) { selection in
            PersonSheet(personID: selection.id)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showingJoin) {
            JoinEventView()
        }
        .sheet(isPresented: $showingHost) {
            HostEventView()
        }
        .sheet(isPresented: $showingEventQR) {
            if let event = model.event {
                EventQRView(event: event)
            }
        }
        .navigationDestination(isPresented: $showingSettings) {
            SettingsView()
        }
        .navigationDestination(isPresented: $showingDebug) {
            DebugPanelView(bluetooth: model.bluetooth, finder: model.finder)
        }
        .onAppear {
            guard let scene = model.screenshotScene, !model.isOpen else { return }
            model.enterScreenshotScene()
            switch scene {
            case "person": selected = model.people.first.map { SelectedPerson(id: $0.id) }
            case "settings": showingSettings = true
            case "debug": showingDebug = true
            case "event-qr": showingEventQR = true
            default: break
            }
        }
    }

    /// Who you are visible to: an event, or everyone nearby with the same purpose.
    @ViewBuilder
    private var eventSection: some View {
        if let event = model.event {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.name)
                        .font(.headline)
                    Text("\(event.purpose.label) · code \(event.displayCode)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button("Show QR code for guests") {
                    showingEventQR = true
                }
                Button("Leave event", role: .destructive) {
                    model.leaveEvent()
                }
            } header: {
                Text("Event")
            } footer: {
                Text("You only see, and are only seen by, people in this event.")
            }
        } else {
            Section {
                Picker("I am here for", selection: Binding(get: { model.purpose }, set: { model.setPurpose($0) })) {
                    ForEach(Purpose.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("I am here for")
            } footer: {
                Text(model.purpose == .dating
                     ? "You see people you are looking for, who are also looking for someone like you."
                     : "You see everyone nearby who is also here to meet people, whatever their gender.")
            }

            Section {
                Button("Join an event") {
                    showingJoin = true
                }
                Button("Host an event") {
                    showingHost = true
                }
            } footer: {
                Text("At an event, guests only see each other. The host shows a QR code to join.")
            }
        }
    }

    static func remaining(until end: Date, from now: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(now).rounded(.up)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

struct PersonRow: View {
    let person: NearbyPerson
    let wave: Wave?
    var showGender = true

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(person.firstName)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text(showGender ? "\(person.gender.label) · \(person.distanceLabel.rawValue)" : person.distanceLabel.rawValue)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            if let status = PersonRow.status(for: wave) {
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote)
                .foregroundStyle(Color(.tertiaryLabel))
        }
    }

    /// A declined wave reads exactly like an unanswered one.
    static func status(for wave: Wave?) -> String? {
        guard let wave else { return nil }
        switch (wave.direction, wave.state) {
        case (.sent, _): return "Waved"
        case (.received, .pending): return "Waved at you"
        case (.received, _): return nil
        }
    }
}

struct IncomingWaveBanner: View {
    @EnvironmentObject private var model: AppModel
    let person: NearbyPerson

    var body: some View {
        VStack(spacing: 12) {
            Text("\(person.firstName) waved")
                .font(.headline)
            HStack(spacing: 12) {
                Button("Not now") {
                    model.decline(person.id)
                }
                .buttonStyle(.bordered)
                Button("Wave back") {
                    model.waveBack(to: person.id)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial)
    }
}
