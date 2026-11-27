import SwiftUI

/// The stage after a mutual wave: swap bios, swap live selfies, or just meet.
struct ConnectedView: View {
    @EnvironmentObject private var model: AppModel
    let connection: Connection
    @State private var takingSelfie = false
    @State private var viewingSelfie: Data?
    @State private var showingSafety = false

    private var name: String { connection.firstName }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("You both waved. Share as much or as little as you like before you meet. Anything you ask for only happens if \(name) agrees, and you both share at the same time.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section("Bio") {
                    bioContent
                }

                Section {
                    photoContent
                } header: {
                    Text("Live selfie")
                } footer: {
                    Text("Yours is taken now with the front camera, which checks for a real face, and MeetCute shows theirs once for \(Connection.selfieViewSeconds) seconds without saving it. That is only as reliable as the app on the other phone, so treat a selfie as a hint, not proof.")
                }

                Section {
                    meetContent
                } header: {
                    Text("Meet")
                } footer: {
                    Text("You can meet without swapping anything, so the first time you see each other is in person.")
                }

                Section {
                    Button("Leave", role: .destructive) {
                        model.leaveConnection()
                    }
                    Button("Leave and block \(name)", role: .destructive) {
                        model.block(connection.peerID)
                    }
                }
            }
            .navigationTitle(name)
        }
        .sheet(isPresented: $takingSelfie) {
            SelfieCaptureView()
        }
        .sheet(isPresented: $showingSafety) {
            SafetySheet {
                model.markSafetySeen()
                model.request(.meet)
            }
        }
        .fullScreenCover(item: Binding(
            get: { viewingSelfie.map { SelfieItem(data: $0) } },
            set: { if $0 == nil { viewingSelfie = nil } }
        )) { item in
            SelfieViewer(data: item.data, name: name) {
                viewingSelfie = nil
            }
        }
        .onChange(of: connection.needsMySelfie) { _, needed in
            if !needed { takingSelfie = false }
        }
        .onChange(of: connection.theirSelfie == nil) { _, wiped in
            // The model wiped the photo (timer, backgrounding): drop the copy on screen too.
            if wiped { viewingSelfie = nil }
        }
    }

    /// Asking or agreeing to meet goes through the safety screen the first time.
    private func askToMeet() {
        if model.hasSeenSafety {
            model.request(.meet)
        } else {
            showingSafety = true
        }
    }

    private struct SelfieItem: Identifiable {
        let id = 0
        let data: Data
    }

    // MARK: - Bio

    @ViewBuilder
    private var bioContent: some View {
        switch connection.bio.phase {
        case .idle:
            Button("Swap bios") { model.request(.bio) }
        case .requestedByMe:
            Label("Asked \(name) to swap bios", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        case .requestedByThem:
            RequestPrompt(text: "\(name) would like to swap bios", accept: "Swap bios", kind: .bio) { model.request(.bio) }
        case .agreed:
            if let theirBio = connection.theirBio {
                Text(theirBio.isEmpty ? "\(name) has not written a bio." : theirBio)
            } else {
                Label("Swapping…", systemImage: "arrow.left.arrow.right")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Selfie

    @ViewBuilder
    private var photoContent: some View {
        switch connection.photo.phase {
        case .idle:
            Button("Swap live selfies") { model.request(.photo) }
        case .requestedByMe:
            Label("Asked \(name) to swap selfies", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        case .requestedByThem:
            RequestPrompt(text: "\(name) would like to swap live selfies", accept: "Swap selfies", kind: .photo) { model.request(.photo) }
        case .agreed:
            if connection.needsMySelfie {
                Button {
                    takingSelfie = true
                } label: {
                    Label("Take your selfie", systemImage: "camera")
                }
            } else if let progress = connection.selfieProgress {
                ProgressView(value: progress) {
                    Text("Sending your selfie…")
                }
            } else if connection.selfieViewed {
                Label("Selfies swapped. \(name)'s photo is gone.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else if connection.canViewSelfie, let selfie = connection.theirSelfie {
                Button {
                    viewingSelfie = selfie
                } label: {
                    Label("View \(name)'s selfie (once, \(Connection.selfieViewSeconds) seconds)", systemImage: "eye")
                }
            } else {
                Label("Waiting for \(name)'s selfie…", systemImage: "hourglass")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Meet

    @ViewBuilder
    private var meetContent: some View {
        switch connection.meet.phase {
        case .idle:
            Button {
                askToMeet()
            } label: {
                Label("Meet now", systemImage: "location.north.line.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        case .requestedByMe:
            Label("Asked \(name) to meet", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        case .requestedByThem:
            RequestPrompt(text: "\(name) would like to meet now", accept: "Meet", kind: .meet) { askToMeet() }
        case .agreed:
            Label("Starting…", systemImage: "location.north.line.fill")
                .foregroundStyle(.secondary)
        }
    }
}

/// "Sam would like to…" with a silent "Not now".
private struct RequestPrompt: View {
    @EnvironmentObject private var model: AppModel
    let text: String
    let accept: String
    let kind: ExchangeKind
    let onAccept: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text)
                .font(.headline)
            HStack(spacing: 12) {
                Button("Not now") { model.declineRequest(kind) }
                    .buttonStyle(.bordered)
                Button(accept) { onAccept() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }
}

struct SelfieCaptureView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = SelfieCamera()

    var body: some View {
        Group {
            if SelfieCamera.isSupported {
                ZStack(alignment: .bottom) {
                    SelfieCameraPreview(session: camera.session)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        Label(
                            camera.faceVerified ? "Real face detected" : "Looking for your face…",
                            systemImage: camera.faceVerified ? "checkmark.seal.fill" : "faceid"
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())

                        Button {
                            if let jpeg = camera.capture() {
                                model.sendSelfie(jpeg)
                                dismiss()
                            }
                        } label: {
                            Text("Take and send")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!camera.faceVerified)

                        Button("Cancel") { dismiss() }
                            .padding(.bottom, 8)
                    }
                    .padding(24)
                }
                .onAppear { camera.start() }
                .onDisappear { camera.stop() }
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "faceid")
                        .font(.system(size: 56))
                        .foregroundStyle(.secondary)
                    Text("A live selfie needs the Face ID camera, which this device (or the Simulator) does not have.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    if model.isDemoSession {
                        Button("Send a demo selfie") {
                            model.sendSelfie(Data())
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("Cancel") { dismiss() }
                }
                .padding(32)
            }
        }
    }
}

/// Shows the other person's selfie once, counts down, then tells the model to wipe it.
struct SelfieViewer: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.isSceneCaptured) private var isSceneCaptured
    let data: Data
    let name: String
    let onFinished: () -> Void

    @State private var remaining = Connection.selfieViewSeconds
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isSceneCaptured {
                Text("Hidden while the screen is being recorded or mirrored.")
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(32)
            } else if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("\(name)'s selfie")
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.square")
                        .font(.system(size: 120))
                    Text("Demo selfie")
                }
                .foregroundStyle(.white)
            }

            VStack {
                Text("\(name) · disappears in \(remaining) s")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.5), in: Capsule())
                Spacer()
                Button("Done") { finish() }
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
            .padding(24)
        }
        .onReceive(timer) { _ in
            remaining -= 1
            if remaining <= 0 {
                finish()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            model.reportScreenshot()
        }
        .onChange(of: isSceneCaptured, initial: true) { _, captured in
            if captured {
                model.reportScreenshot()
            }
        }
        .onDisappear {
            model.finishViewingSelfie()
        }
    }

    private func finish() {
        model.finishViewingSelfie()
        onFinished()
    }
}
