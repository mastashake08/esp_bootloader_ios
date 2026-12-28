import BootloaderKit
import SwiftUI
import UniformTypeIdentifiers

/// The slots of one device. Connects when it appears and disconnects when it goes away.
struct DeviceView: View {
    let name: String
    let isDemo: Bool

    @Environment(BluetoothCentral.self) private var central
    @State private var session: DeviceSession
    /// The slot that the person is choosing a file for.
    @State private var targetSlot: AppSlot?
    @State private var isChoosingFile = false
    @State private var candidate: InstallCandidate?
    @State private var appToRemove: AppSlot?

    init(name: String, isDemo: Bool, makeConnection: @escaping () -> any DeviceConnection) {
        self.name = name
        self.isDemo = isDemo
        _session = State(initialValue: DeviceSession(makeConnection: makeConnection))
    }

    var body: some View {
        content
            .navigationTitle(name)
            .navigationBarBackButtonHidden(session.installation != nil)
            .toolbar {
                if session.phase == .ready {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await session.refresh() }
                    }
                    .disabled(session.isBusy)
                }
            }
            .task { await session.connect() }
            .onDisappear {
                session.close()
                setInstalling(false)
            }
            .onChange(of: session.installation != nil) { _, isInstalling in
                setInstalling(isInstalling)
            }
            .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.data]) { result in
                if let targetSlot {
                    Task { await openFile(result, for: targetSlot) }
                }
            }
            .sheet(item: $candidate) { candidate in
                InstallView(candidate: candidate) { startAfterwards in
                    Task {
                        await session.install(
                            candidate.image, name: candidate.name, slot: candidate.target.slot,
                            startAfterwards: startAfterwards)
                    }
                }
            }
            .confirmationDialog(
                "Remove \(appToRemove?.displayName ?? "")?", isPresented: isPresent($appToRemove),
                titleVisibility: .visible, presenting: appToRemove
            ) { app in
                Button("Remove", role: .destructive) {
                    Task { await session.remove(app) }
                }
            } message: { _ in
                Text("To use the app again, you have to install it again.")
            }
            .alert("That Didn't Work", isPresented: isPresent($session.errorMessage), presenting: session.errorMessage) {
                _ in Button("OK") {}
            } message: { message in
                Text(message)
            }
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .connecting:
            ProgressView("Connecting…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .pairing:
            ContentUnavailableView {
                Label("Pairing", systemImage: "lock.shield")
            } description: {
                Text("When you are asked for a PIN, enter the six digits that the device shows.")
            } actions: {
                ProgressView()
            }
        case .ready:
            slots
        case .started(let app):
            ContentUnavailableView {
                Label("\(app) Started", systemImage: "checkmark.circle")
            } description: {
                Text("The device now runs this app. To manage its apps again, return to the launcher on the device.")
            } actions: {
                connectButton("Connect Again")
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Not Connected", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                connectButton("Try Again")
            }
        }
    }

    private var slots: some View {
        List {
            Section {
                ForEach(session.apps) { app in
                    SlotRow(
                        app: app,
                        installation: session.installation?.slot == app.slot ? session.installation : nil,
                        isDemo: isDemo,
                        start: { Task { await session.start(app) } },
                        chooseFile: {
                            targetSlot = app
                            isChoosingFile = true
                        },
                        useSample: {
                            candidate = InstallCandidate(
                                image: SimulatedDevice.sampleImage, fileName: "sample_app.bin", target: app)
                        },
                        remove: { appToRemove = app },
                        cancel: { session.cancelInstall() }
                    )
                    .disabled(session.isBusy && session.installation?.slot != app.slot)
                }
            } footer: {
                if session.installation != nil {
                    Text("Keep this app open and stay near the device until the install is done.")
                }
            }
        }
    }

    private func connectButton(_ title: LocalizedStringKey) -> some View {
        Button(title) {
            Task { await session.connect() }
        }
        .buttonStyle(.borderedProminent)
    }

    private func openFile(_ result: Result<URL, any Error>, for target: AppSlot) async {
        do {
            let url = try result.get()
            let image = try await Self.readImage(url)
            candidate = InstallCandidate(image: image, fileName: url.lastPathComponent, target: target)
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

    /// Off the main actor, because a file in iCloud may have to be downloaded first.
    private nonisolated static func readImage(_ url: URL) async throws -> AppImage {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try AppImage(data: Data(contentsOf: url))
    }

    private func setInstalling(_ isInstalling: Bool) {
        central.isInstalling = isInstalling
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = isInstalling
        #endif
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding {
            value.wrappedValue != nil
        } set: { isPresented in
            if !isPresented {
                value.wrappedValue = nil
            }
        }
    }
}
