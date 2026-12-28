import BootloaderKit
import Foundation

/// A device that a `DeviceSession` can talk to.
@MainActor
protocol DeviceConnection: DeviceLink {
    var onStatus: (Data) -> Void { get set }
    /// Called when the connection goes away after `open` has returned.
    var onDisconnect: () -> Void { get set }
    /// Connects, pairs if the device asks for it, and starts receiving status messages.
    func open(onConnect: () -> Void) async throws
    func close()
}

/// Connects to the simulated device in BootloaderKit.
final class DemoConnection: DeviceConnection {
    private let device: SimulatedDevice
    var onDisconnect: () -> Void = {}

    init(device: SimulatedDevice) {
        self.device = device
    }

    var onStatus: (Data) -> Void {
        get { device.onStatus }
        set { device.onStatus = newValue }
    }

    var maximumDataLength: Int { device.maximumDataLength }

    func open(onConnect: () -> Void) async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    func close() {
        device.onStatus = { _ in }
    }

    func writeControl(_ data: Data) async throws {
        try await device.writeControl(data)
    }

    func writeData(_ data: Data) async throws {
        try await device.writeData(data)
    }
}
