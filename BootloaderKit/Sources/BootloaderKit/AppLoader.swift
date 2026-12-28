import Foundation

/// A connection to a device. CoreBluetooth provides the real one.
@MainActor
public protocol DeviceLink: AnyObject {
    /// The longest value that one write to the data characteristic can carry.
    var maximumDataLength: Int { get }
    /// Writes to the control characteristic, with response.
    func writeControl(_ data: Data) async throws
    /// Writes to the data characteristic, without response. Returns once the link can take more.
    func writeData(_ data: Data) async throws
}

/// Lists, installs, launches and removes the apps on a device. Runs one command at a time.
@MainActor
public final class AppLoader {
    private let link: any DeviceLink
    private let events = EventQueue()
    private let commandTimeout: Duration
    private let progressTimeout: Duration
    private static let maximumStalls = 10
    /// Each data packet starts with its offset in the image.
    private static let packetHeaderLength = 4

    /// The device checks a whole image before it answers Finish, which takes a few seconds.
    public init(link: any DeviceLink, commandTimeout: Duration = .seconds(20), progressTimeout: Duration = .seconds(2)) {
        self.link = link
        self.commandTimeout = commandTimeout
        self.progressTimeout = progressTimeout
    }

    /// Pass every notification of the status characteristic to this, in order.
    public func receive(_ message: Data) {
        if let event = Event(message) {
            events.push(event)
        }
    }

    /// Call this when the connection is lost. The current command and all later ones fail.
    public func disconnected() {
        events.fail(.disconnected)
    }

    public func list() async throws -> [AppSlot] {
        try await send(.list)
        var apps: [AppSlot] = []
        while true {
            switch try await answer(to: .list) {
            case .app(let app): apps.append(app)
            case .done: return apps
            default: break
            }
        }
    }

    public func launch(slot: Int) async throws {
        try await run(.launch(slot: UInt8(slot)))
    }

    public func remove(slot: Int) async throws {
        try await run(.remove(slot: UInt8(slot)))
    }

    /// Replaces what is in the slot. If this fails or its task is cancelled, the slot is left empty.
    public func install(_ image: AppImage, slot: Int, progress: (_ received: Int) -> Void = { _ in }) async throws {
        let begin = Command.begin(slot: UInt8(slot), size: UInt32(image.data.count))
        do {
            try await send(begin)
            var window: Int?
            while window == nil {
                if case .ready(let size) = try await answer(to: begin) {
                    window = Int(size)
                }
            }
            try await sendImage(image.data, window: window!, begin: begin, progress: progress)
            try await run(.finish)
        } catch let error where Self.leavesInstallOpen(error) {
            // This task may be cancelled, and then it could not wait for the device any more.
            await Task { try? await run(.abort) }.value
            throw error
        }
    }

    /// The device ends an install by itself when it reports an error or loses the connection.
    private static func leavesInstallOpen(_ error: any Error) -> Bool {
        switch error as? LoaderError {
        case .device, .disconnected: false
        default: true
        }
    }

    private func sendImage(_ image: Data, window: Int, begin: Command, progress: (Int) -> Void) async throws {
        var sent = 0
        var acknowledged = 0
        var stalls = 0
        while acknowledged < image.count {
            let length = min(link.maximumDataLength, TransferProtocol.maximumWriteLength) - Self.packetHeaderLength
            let end = min(sent + length, image.count)
            if sent < image.count, end - acknowledged <= window {
                try Task.checkCancellation()
                let start = image.startIndex
                try await link.writeData(Data(littleEndian: UInt32(sent)) + image[start + sent..<start + end])
                sent = end
                if events.isEmpty {
                    continue
                }
            }

            let event: Event
            do {
                event = try await answer(to: begin, timeout: progressTimeout)
            } catch LoaderError.noAnswer {
                stalls += 1
                if stalls > Self.maximumStalls {
                    throw LoaderError.noAnswer
                }
                sent = acknowledged
                continue
            }
            let offset: Int
            switch event {
            case .acknowledge(let value):
                offset = Int(value)
                sent = max(sent, offset)
            case .gap(let value):
                offset = Int(value)
                sent = offset
            default:
                continue
            }
            if offset > acknowledged {
                acknowledged = offset
                stalls = 0
                progress(acknowledged)
            }
        }
    }

    private func run(_ command: Command) async throws {
        try await send(command)
        while true {
            if case .done = try await answer(to: command) {
                return
            }
        }
    }

    private func send(_ command: Command) async throws {
        events.removeAll()  // left over from an earlier command
        try await link.writeControl(command.encoded)
    }

    /// The next event, except for the late answers to earlier commands.
    private func answer(to command: Command, timeout: Duration? = nil) async throws -> Event {
        while true {
            let event = try await events.next(timeout: timeout ?? commandTimeout)
            switch event {
            case .done(let code) where code != command.code:
                continue
            case .error(let code, _) where code != command.code:
                continue
            case .error(_, let code):
                throw LoaderError.device(code: code)
            default:
                return event
            }
        }
    }
}
