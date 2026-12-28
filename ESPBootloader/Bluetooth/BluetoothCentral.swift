import BootloaderKit
@preconcurrency import CoreBluetooth
import Observation

struct NearbyDevice: Identifiable {
    let peripheral: CBPeripheral
    var name: String
    var signalStrength: Int
    var lastSeen: Date

    var id: UUID { peripheral.identifier }
}

/// Finds the devices whose launcher is running, and hands out connections to them.
@MainActor
@Observable
final class BluetoothCentral: NSObject {
    private(set) var state = CBManagerState.unknown
    private(set) var devices: [NearbyDevice] = []
    /// This device stays in the list even when it stops advertising.
    var selectedDevice: UUID?
    /// Scanning slows down a transfer, so it pauses during an install.
    var isInstalling = false {
        didSet { updateScanning() }
    }

    @ObservationIgnored private var manager: CBCentralManager!
    @ObservationIgnored private var connections: [UUID: BluetoothConnection] = [:]
    private static let service = CBUUID(string: TransferProtocol.serviceUUID)
    private static let visibleTime: TimeInterval = 10

    override init() {
        super.init()
        manager = CBCentralManager(delegate: self, queue: .main)
    }

    func connection(to device: NearbyDevice) -> BluetoothConnection {
        let connection = BluetoothConnection(peripheral: device.peripheral, manager: manager)
        connections[device.id] = connection
        return connection
    }

    /// Runs until its task is cancelled.
    func removeOutOfRangeDevices() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard manager.isScanning else { continue }
            let oldest = Date.now.addingTimeInterval(-Self.visibleTime)
            devices.removeAll { $0.lastSeen < oldest && $0.id != selectedDevice && $0.peripheral.state == .disconnected }
        }
    }

    private func updateScanning() {
        guard state == .poweredOn, !isInstalling else {
            if manager.isScanning {
                manager.stopScan()
            }
            return
        }
        for index in devices.indices {
            devices[index].lastSeen = .now
        }
        manager.scanForPeripherals(
            withServices: [Self.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }
}

extension BluetoothCentral: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        if state != .poweredOn {
            devices.removeAll()
            connections.values.forEach { $0.didDisconnect(error: nil) }
        }
        updateScanning()
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any],
        rssi: NSNumber
    ) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        if let index = devices.firstIndex(where: { $0.id == peripheral.identifier }) {
            // Devices advertise many times a second, which is more often than the list needs to change.
            guard devices[index].lastSeen.timeIntervalSinceNow < -1 else { return }
            devices[index].lastSeen = .now
            devices[index].signalStrength = rssi.intValue
            if let advertisedName {
                devices[index].name = advertisedName
            }
        } else {
            let name = advertisedName ?? peripheral.name ?? "ESP32"
            devices.append(
                NearbyDevice(peripheral: peripheral, name: name, signalStrength: rssi.intValue, lastSeen: .now))
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connections[peripheral.identifier]?.didConnect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        connections[peripheral.identifier]?.didDisconnect(error: error)
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?
    ) {
        connections[peripheral.identifier]?.didDisconnect(error: error)
    }
}
