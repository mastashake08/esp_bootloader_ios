import Foundation
import Testing

@testable import BootloaderKit

@MainActor
struct SimulatedDeviceTests {
    private func connect(bytesPerSecond: Int? = nil) -> (AppLoader, SimulatedDevice) {
        let device = SimulatedDevice(bytesPerSecond: bytesPerSecond)
        let loader = AppLoader(link: device, commandTimeout: .seconds(2), progressTimeout: .milliseconds(50))
        device.onStatus = { loader.receive($0) }
        return (loader, device)
    }

    @Test func installsLaunchesAndRemoves() async throws {
        let (loader, _) = connect()
        #expect(try await loader.list().map(\.isInstalled) == [true, true, false])

        var received = 0
        try await loader.install(SimulatedDevice.sampleImage, slot: 2) { received = $0 }
        #expect(received == SimulatedDevice.sampleImage.data.count)
        #expect(try await loader.list()[2].name == "sample_app")

        try await loader.launch(slot: 2)
        try await loader.remove(slot: 2)
        #expect(try await loader.list()[2].isInstalled == false)
        await #expect(throws: LoaderError.device(code: 0x105)) { try await loader.launch(slot: 2) }
    }

    @Test func cancellingAnInstallLeavesTheDeviceUsable() async throws {
        let (loader, _) = connect(bytesPerSecond: 100_000)
        let install = Task { try await loader.install(SimulatedDevice.sampleImage, slot: 0) }
        try await Task.sleep(for: .milliseconds(100))
        install.cancel()
        await #expect(throws: CancellationError.self) { try await install.value }

        #expect(try await loader.list()[0].isInstalled == false)
        try await loader.install(SimulatedDevice.sampleImage, slot: 0)
    }

    @Test func losingTheConnectionEndsTheCommand() async throws {
        let device = SimulatedDevice()  // its answers go nowhere
        let loader = AppLoader(link: device)
        let list = Task { try await loader.list() }
        try await Task.sleep(for: .milliseconds(20))
        loader.disconnected()
        await #expect(throws: LoaderError.disconnected) { try await list.value }
        await #expect(throws: LoaderError.disconnected) { try await loader.launch(slot: 0) }
    }

    @Test func givesUpWithoutAnswers() async {
        let loader = AppLoader(link: SimulatedDevice(), commandTimeout: .milliseconds(20))
        await #expect(throws: LoaderError.noAnswer) { try await loader.list() }
    }
}
