import Foundation

/// The BLE messages of esp_bootloader, described in its docs/ble-protocol.md. Numbers are little-endian.
public enum TransferProtocol {
    public static let serviceUUID = "D9F50001-6C1B-4B0E-9C39-3A5D8E7F2B10"
    public static let controlUUID = "D9F50002-6C1B-4B0E-9C39-3A5D8E7F2B10"
    public static let dataUUID = "D9F50003-6C1B-4B0E-9C39-3A5D8E7F2B10"
    public static let statusUUID = "D9F50004-6C1B-4B0E-9C39-3A5D8E7F2B10"

    /// The longest value that BLE allows in one write.
    public static let maximumWriteLength = 512
}

/// Written to the control characteristic.
enum Command: Equatable {
    case begin(slot: UInt8, size: UInt32)
    case finish
    case abort
    case launch(slot: UInt8)
    case remove(slot: UInt8)
    case list

    var code: UInt8 {
        switch self {
        case .begin: 0x01
        case .finish: 0x02
        case .abort: 0x03
        case .launch: 0x04
        case .remove: 0x05
        case .list: 0x06
        }
    }

    var encoded: Data {
        switch self {
        case .begin(let slot, let size): Data([code, slot]) + Data(littleEndian: size)
        case .launch(let slot), .remove(let slot): Data([code, slot])
        case .finish, .abort, .list: Data([code])
        }
    }
}

/// Received from the status characteristic.
enum Event: Equatable {
    case done(command: UInt8)
    case error(command: UInt8, code: UInt32)
    case ready(window: UInt32)
    case acknowledge(offset: UInt32)
    case gap(offset: UInt32)
    case app(AppSlot)

    /// Nil for a message that is malformed or unknown.
    init?(_ message: Data) {
        var reader = ByteReader(message)
        guard let kind = reader.readByte() else { return nil }
        switch kind {
        case 0x80:
            guard let command = reader.readByte() else { return nil }
            self = .done(command: command)
        case 0x81:
            guard let command = reader.readByte(), let code = reader.readUInt32() else { return nil }
            self = .error(command: command, code: code)
        case 0x82:
            guard let window = reader.readUInt32() else { return nil }
            self = .ready(window: window)
        case 0x83:
            guard let offset = reader.readUInt32() else { return nil }
            self = .acknowledge(offset: offset)
        case 0x84:
            guard let offset = reader.readUInt32() else { return nil }
            self = .gap(offset: offset)
        case 0x85:
            guard let slot = reader.readByte(), let flags = reader.readByte(), let capacity = reader.readUInt32(),
                let name = reader.readString(), let version = reader.readString()
            else { return nil }
            self = .app(
                AppSlot(
                    slot: Int(slot), isInstalled: flags & 1 != 0, isRunning: flags & 2 != 0,
                    capacity: Int(capacity), name: name, version: version))
        default:
            return nil
        }
    }
}

/// One slot on the device, and the app in it.
public struct AppSlot: Identifiable, Equatable, Sendable {
    public let slot: Int
    public let isInstalled: Bool
    public let isRunning: Bool
    /// The largest app that fits, in bytes.
    public let capacity: Int
    public let name: String
    public let version: String

    public var id: Int { slot }

    public init(slot: Int, isInstalled: Bool, isRunning: Bool, capacity: Int, name: String, version: String) {
        self.slot = slot
        self.isInstalled = isInstalled
        self.isRunning = isRunning
        self.capacity = capacity
        self.name = name
        self.version = version
    }
}
