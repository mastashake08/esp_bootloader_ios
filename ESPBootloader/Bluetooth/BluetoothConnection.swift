import BootloaderKit
@preconcurrency import CoreBluetooth

enum ConnectionError: LocalizedError {
    case unreachable
    case pairingFailed
    case staleBond
    case notABootloader

    var errorDescription: String? {
        switch self {
        case .unreachable:
            "The device did not answer. Check that it is in range and that its launcher is running."
        case .pairingFailed:
            "Pairing did not work. The device shows a new PIN each time you connect."
        case .staleBond:
            "This device was paired before and no longer knows it. Remove it in the Bluetooth settings, then try again."
        case .notABootloader:
            "This device does not offer the esp_bootloader service."
        }
    }
}

/// One Bluetooth connection, from connecting to closing. Make a new one to connect again.
final class BluetoothConnection: NSObject, DeviceConnection {
    var onStatus: (Data) -> Void = { _ in }
    var onDisconnect: () -> Void = {}

    private let peripheral: CBPeripheral
    private let manager: CBCentralManager
    private var control: CBCharacteristic?
    private var data: CBCharacteristic?

    private enum Stage { case idle, connecting, connected, open, closed }
    private var stage = Stage.idle
    /// Waits for each of the steps in `open`, one after the other.
    private var step: CheckedContinuation<Void, any Error>?
    private var controlWrite: CheckedContinuation<Void, any Error>?
    private var dataReady: CheckedContinuation<Void, any Error>?

    private static let connectTimeout = Duration.seconds(10)
    private static let service = CBUUID(string: TransferProtocol.serviceUUID)
    private static let controlUUID = CBUUID(string: TransferProtocol.controlUUID)
    private static let dataUUID = CBUUID(string: TransferProtocol.dataUUID)
    private static let statusUUID = CBUUID(string: TransferProtocol.statusUUID)

    init(peripheral: CBPeripheral, manager: CBCentralManager) {
        self.peripheral = peripheral
        self.manager = manager
        super.init()
    }

    var maximumDataLength: Int {
        peripheral.maximumWriteValueLength(for: .withoutResponse)
    }

    func open(onConnect: () -> Void) async throws {
        guard stage == .idle, manager.state == .poweredOn else { throw ConnectionError.unreachable }
        stage = .connecting
        peripheral.delegate = self

        // CoreBluetooth itself never gives up on connecting.
        let timer = Task {
            try await Task.sleep(for: Self.connectTimeout)
            if stage == .connecting {
                end(with: ConnectionError.unreachable)
            }
        }
        defer { timer.cancel() }
        try await waitForStep { manager.connect(peripheral) }
        onConnect()

        try await waitForStep { peripheral.discoverServices([Self.service]) }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            throw ConnectionError.notABootloader
        }
        try await waitForStep {
            peripheral.discoverCharacteristics([Self.controlUUID, Self.dataUUID, Self.statusUUID], for: service)
        }
        func characteristic(_ uuid: CBUUID) throws -> CBCharacteristic {
            guard let found = service.characteristics?.first(where: { $0.uuid == uuid }) else {
                throw ConnectionError.notABootloader
            }
            return found
        }
        control = try characteristic(Self.controlUUID)
        data = try characteristic(Self.dataUUID)
        let status = try characteristic(Self.statusUUID)
        // The status is protected, so this is where the system asks for the PIN.
        try await waitForStep { peripheral.setNotifyValue(true, for: status) }
        stage = .open
    }

    func close() {
        onDisconnect = {}
        end(with: LoaderError.disconnected)
    }

    func writeControl(_ value: Data) async throws {
        guard stage == .open, let control else { throw LoaderError.disconnected }
        try await withCheckedThrowingContinuation { continuation in
            controlWrite = continuation
            peripheral.writeValue(value, for: control, type: .withResponse)
        }
    }

    func writeData(_ value: Data) async throws {
        guard stage == .open, let data else { throw LoaderError.disconnected }
        if !peripheral.canSendWriteWithoutResponse {
            try await withCheckedThrowingContinuation { dataReady = $0 }
        }
        peripheral.writeValue(value, for: data, type: .withoutResponse)
    }

    func didConnect() {
        guard stage == .connecting else { return }
        stage = .connected
        finishStep(error: nil)
    }

    func didDisconnect(error: (any Error)?) {
        let failure: any Error
        switch stage {
        case .idle, .closed: return
        case .connecting: failure = Self.isStaleBond(error) ? ConnectionError.staleBond : ConnectionError.unreachable
        case .connected: failure = Self.isStaleBond(error) ? ConnectionError.staleBond : ConnectionError.pairingFailed
        case .open: failure = LoaderError.disconnected
        }
        let wasOpen = stage == .open
        end(with: failure)
        if wasOpen {
            onDisconnect()
        }
    }

    private func waitForStep(_ start: () -> Void) async throws {
        guard stage != .closed else { throw LoaderError.disconnected }
        try await withCheckedThrowingContinuation { continuation in
            step = continuation
            start()
        }
    }

    private func finishStep(error: (any Error)?) {
        let continuation = step
        step = nil
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
    }

    /// Ends everything that waits, and the connection.
    private func end(with error: any Error) {
        guard stage != .closed else { return }
        let wasStarted = stage != .idle
        stage = .closed
        if wasStarted {
            manager.cancelPeripheralConnection(peripheral)
        }
        finishStep(error: error)
        controlWrite?.resume(throwing: error)
        controlWrite = nil
        dataReady?.resume(throwing: error)
        dataReady = nil
    }

    private static func isStaleBond(_ error: (any Error)?) -> Bool {
        (error as? CBError)?.code == .peerRemovedPairingInformation
    }

    private static func isPairingError(_ error: any Error) -> Bool {
        switch (error as? CBATTError)?.code {
        case .insufficientAuthentication, .insufficientEncryption, .insufficientAuthorization: true
        default: false
        }
    }
}

extension BluetoothConnection: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        finishStep(error: error)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        finishStep(error: error)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        finishStep(error: error.map { Self.isPairingError($0) ? ConnectionError.pairingFailed : $0 })
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if characteristic.uuid == Self.statusUUID, let value = characteristic.value {
            onStatus(value)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let continuation = controlWrite
        controlWrite = nil
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        dataReady?.resume()
        dataReady = nil
    }
}
