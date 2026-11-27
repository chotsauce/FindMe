import SwiftUI
import VisionKit

/// Join an event by scanning its QR code or typing its code.
struct JoinEventView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var typedCode = ""
    @State private var problem: String?

    private var canScan: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            Form {
                if canScan {
                    Section {
                        QRScannerView { payload in
                            join(Event(qrPayload: payload), failure: "That QR code is not a MeetCute event.")
                        }
                        .frame(height: 280)
                        .listRowInsets(EdgeInsets())
                    } header: {
                        Text("Scan the event's QR code")
                    }
                }

                Section {
                    TextField("Event code", text: $typedCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.title3.monospaced())
                    Button("Join") {
                        join(Event(typedCode: typedCode), failure: "That is not a valid event code. Codes have 7 letters and numbers.")
                    }
                    .disabled(typedCode.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text(canScan ? "Or type the code" : "Type the event code")
                } footer: {
                    if let problem {
                        Text(problem)
                            .foregroundStyle(.red)
                    } else {
                        Text("In an event you only see, and are only seen by, other people in the same event.")
                    }
                }
            }
            .navigationTitle("Join an event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func join(_ event: Event?, failure: String) {
        guard let event else {
            problem = failure
            return
        }
        model.joinEvent(event)
        dismiss()
    }
}

/// Create an event. The host joins it too and shows the QR code to guests.
struct HostEventView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var purpose: Purpose = .people

    var body: some View {
        NavigationStack {
            Form {
                Section("Event name") {
                    TextField("For example: Friday Mixer", text: $name)
                }
                Section {
                    Picker("This event is for", selection: $purpose) {
                        ForEach(Purpose.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("This event is for")
                } footer: {
                    Text(purpose == .dating
                         ? "Guests see people they are looking for, who are also looking for someone like them."
                         : "Every guest can see every other guest, whatever their gender.")
                }
                Section {
                    Button("Create event") {
                        model.joinEvent(Event(name: name, purpose: purpose))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("You join the event yourself and get a QR code for guests to scan. Events end after 24 hours.")
                }
            }
            .navigationTitle("Host an event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// The QR code and typed code for the current event, for guests to join.
struct EventQRView: View {
    @Environment(\.dismiss) private var dismiss
    let event: Event

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(event.name)
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)
                Text(event.purpose.label)
                    .foregroundStyle(.secondary)

                if let image = QRCode.image(for: event.qrPayload) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 20))
                        .frame(maxWidth: 300)
                        .accessibilityLabel("QR code to join \(event.name)")
                }

                VStack(spacing: 4) {
                    Text("Or type this code")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(event.displayCode)
                        .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                        .textSelection(.enabled)
                }

                Text("In MeetCute: Join an event, then scan or type.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// Live camera view that reports the text of the first QR code it sees.
struct QRScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onScan: (String) -> Void
        private var reported = false

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !reported else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let text = barcode.payloadStringValue {
                    reported = true
                    onScan(text)
                    return
                }
            }
        }
    }
}
