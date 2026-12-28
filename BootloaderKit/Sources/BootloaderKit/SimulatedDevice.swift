import Foundation

/// A device in memory that answers like the launcher does, for trying the app without hardware.
@MainActor
public final class SimulatedDevice: DeviceLink {
    public let maximumDataLength = 512
    /// Receives what a real device would send on the status characteristic.
    public var onStatus: (Data) -> Void = { _ in }

    private struct Install {
        let slot: Int
        let size: Int
        var data = Data()
        var acknowledged = 0
    }

    private var apps: [AppSlot]
    private var install: Install?
    private let bytesPerSecond: Int?
    private static let window = 8 * 1024

    /// Data arrives as fast as possible when `bytesPerSecond` is nil.
    public init(bytesPerSecond: Int? = nil) {
        self.bytesPerSecond = bytesPerSecond
        apps = [
            Self.slot(0, name: "weather_station", version: "1.4.0"),
            Self.slot(1, name: "led_matrix", version: "0.9.2"),
            Self.slot(2),
        ]
    }

    private static func slot(_ slot: Int, name: String = "", version: String = "") -> AppSlot {
        AppSlot(
            slot: slot, isInstalled: !name.isEmpty, isRunning: false, capacity: 0xF0000, name: name, version: version)
    }

    /// A made-up app image that this device accepts.
    public nonisolated static let sampleImage: AppImage = {
        func padded(_ text: String, to count: Int) -> Data {
            Data(text.utf8) + Data(count: count - text.utf8.count)
        }
        var data = Data([0xE9, 1]) + Data(count: 30)
        data += Data(littleEndian: 0xABCD_5432) + Data(count: 12)
        data += padded("1.0.0", to: 32) + padded("sample_app", to: 32)
        data += padded("09:30:00", to: 16) + padded("Dec 28 2026", to: 16) + padded("v6.1.1", to: 32)
        data += Data(count: 240 * 1024 - data.count)
        do {
            return try AppImage(data: data)
        } catch {
            preconditionFailure("The sample image is invalid: \(error)")
        }
    }()

    public func writeControl(_ data: Data) async throws {
        var reader = ByteReader(data)
        guard let command = reader.readByte() else { return }
        switch command {
        case 0x01:
            guard let slot = reader.readByte(), let size = reader.readUInt32() else { return }
            begin(slot: Int(slot), size: Int(size))
        case 0x02:
            finish()
        case 0x03:
            install = nil
            onStatus(Data([0x80, command]))
        case 0x04, 0x05:
            guard let slot = reader.readByte(), apps.indices.contains(Int(slot)) else {
                return fail(command, 0x105)
            }
            if command == 0x05 {
                apps[Int(slot)] = Self.slot(Int(slot))
            } else if !apps[Int(slot)].isInstalled {
                return fail(command, 0x105)
            }
            onStatus(Data([0x80, command]))
        case 0x06:
            for app in apps {
                var message = Data([0x85, UInt8(app.slot), app.isInstalled ? 1 : 0])
                message += Data(littleEndian: UInt32(app.capacity))
                for text in [app.name, app.version] {
                    message += Data([UInt8(text.utf8.count)]) + Data(text.utf8)
                }
                onStatus(message)
            }
            onStatus(Data([0x80, command]))
        default:
            fail(command, 0x102)
        }
    }

    public func writeData(_ data: Data) async throws {
        if let bytesPerSecond {
            try await Task.sleep(for: .seconds(Double(data.count) / Double(bytesPerSecond)))
        }
        var reader = ByteReader(data)
        // This link loses nothing, so packets always arrive in order.
        guard var current = install, let offset = reader.readUInt32(), Int(offset) == current.data.count else { return }
        current.data += data.dropFirst(4)
        let received = current.data.count
        if received == current.size || received - current.acknowledged >= Self.window / 4 {
            current.acknowledged = received
            onStatus(Data([0x83]) + Data(littleEndian: UInt32(received)))
        }
        install = current
    }

    private func begin(slot: Int, size: Int) {
        guard apps.indices.contains(slot) else { return fail(0x01, 0x105) }
        guard size <= apps[slot].capacity else { return fail(0x01, 0x104) }
        apps[slot] = Self.slot(slot)
        install = Install(slot: slot, size: size)
        onStatus(Data([0x82]) + Data(littleEndian: UInt32(Self.window)))
    }

    private func finish() {
        guard let finished = install else { return fail(0x02, 0x103) }
        install = nil
        guard let image = try? AppImage(data: finished.data), finished.data.count == finished.size else {
            return fail(0x02, 0x1503)
        }
        apps[finished.slot] = Self.slot(
            finished.slot, name: image.description?.name ?? "app", version: image.description?.version ?? "")
        onStatus(Data([0x80, 0x02]))
    }

    private func fail(_ command: UInt8, _ code: UInt32) {
        onStatus(Data([0x81, command]) + Data(littleEndian: code))
    }
}
