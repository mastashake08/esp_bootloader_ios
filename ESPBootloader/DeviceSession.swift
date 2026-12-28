import BootloaderKit
import Foundation
import Observation

/// What the screen of one device shows, and the actions on it.
@MainActor
@Observable
final class DeviceSession {
    enum Phase: Equatable {
        case connecting
        case pairing
        case ready
        /// The device restarted into this app, which ends the connection.
        case started(app: String)
        case failed(message: String)
    }

    struct Installation: Equatable {
        let slot: Int
        let name: String
        let size: Int
        var received = 0
    }

    private(set) var phase = Phase.connecting
    private(set) var apps: [AppSlot] = []
    private(set) var installation: Installation?
    /// True while the device works on a command. It handles one at a time.
    private(set) var isBusy = false
    var errorMessage: String?

    private let makeConnection: () -> any DeviceConnection
    private var connection: (any DeviceConnection)?
    private var loader: AppLoader?
    private var installTask: Task<Void, any Error>?

    init(makeConnection: @escaping () -> any DeviceConnection) {
        self.makeConnection = makeConnection
    }

    func connect() async {
        close()
        phase = .connecting
        let connection = makeConnection()
        let loader = AppLoader(link: connection)
        self.connection = connection
        self.loader = loader
        connection.onStatus = { [weak loader] in loader?.receive($0) }
        connection.onDisconnect = { [weak self, weak loader] in
            loader?.disconnected()
            // A connection that has been replaced has nothing more to say.
            if let self, self.loader === loader {
                self.connectionLost()
            }
        }
        do {
            try await connection.open { phase = .pairing }
            let apps = try await loader.list()
            guard self.loader === loader else { return }
            self.apps = apps
            phase = .ready
        } catch {
            guard self.loader === loader else { return }
            close()
            phase = .failed(message: error.localizedDescription)
        }
    }

    func close() {
        installTask?.cancel()
        connection?.close()
        connection = nil
        loader = nil
    }

    func refresh() async {
        await perform { loader in
            self.apps = try await loader.list()
        }
    }

    func start(_ app: AppSlot) async {
        await perform { loader in
            try await self.start(slot: app.slot, name: app.displayName, loader: loader)
        }
    }

    func remove(_ app: AppSlot) async {
        await perform { loader in
            try await loader.remove(slot: app.slot)
            self.apps = try await loader.list()
        }
    }

    func install(_ image: AppImage, name: String, slot: Int, startAfterwards: Bool) async {
        await perform { loader in
            self.installation = Installation(slot: slot, name: name, size: image.data.count)
            defer { self.installation = nil }
            let task = Task {
                try await loader.install(image, slot: slot) { self.installation?.received = $0 }
            }
            self.installTask = task
            defer { self.installTask = nil }
            do {
                try await task.value
            } catch {
                // A failed or cancelled install leaves the slot empty.
                if let apps = try? await loader.list() {
                    self.apps = apps
                }
                throw error
            }
            self.apps = try await loader.list()
            if startAfterwards {
                try await self.start(slot: slot, name: name, loader: loader)
            }
        }
    }

    func cancelInstall() {
        installTask?.cancel()
    }

    private func start(slot: Int, name: String, loader: AppLoader) async throws {
        try await loader.launch(slot: slot)
        phase = .started(app: name)
        close()
    }

    private func perform(_ action: (AppLoader) async throws -> Void) async {
        guard let loader, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await action(loader)
        } catch is CancellationError {
            // The person asked for it.
        } catch LoaderError.disconnected {
            // The screen already says so.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func connectionLost() {
        guard phase == .ready else { return }
        phase = .failed(message: LoaderError.disconnected.localizedDescription)
        close()
    }
}

extension AppSlot {
    var displayName: String { name.isEmpty ? "App \(slot)" : name }
}
