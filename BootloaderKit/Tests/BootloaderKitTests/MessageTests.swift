import Foundation
import Testing

@testable import BootloaderKit

struct MessageTests {
    @Test func encodesCommands() {
        #expect(Command.begin(slot: 2, size: 0x0102_0304).encoded == Data([1, 2, 4, 3, 2, 1]))
        #expect(Command.finish.encoded == Data([2]))
        #expect(Command.abort.encoded == Data([3]))
        #expect(Command.launch(slot: 7).encoded == Data([4, 7]))
        #expect(Command.remove(slot: 1).encoded == Data([5, 1]))
        #expect(Command.list.encoded == Data([6]))
    }

    @Test func decodesEvents() {
        #expect(Event(Data([0x80, 6])) == .done(command: 6))
        #expect(Event(Data([0x81, 1, 0x04, 0x01, 0, 0])) == .error(command: 1, code: 0x104))
        #expect(Event(Data([0x82, 0, 0x20, 0, 0])) == .ready(window: 8192))
        #expect(Event(Data([0x83, 1, 0, 0, 0x80])) == .acknowledge(offset: 0x8000_0001))
        #expect(Event(Data([0x84, 5, 0, 0, 0])) == .gap(offset: 5))
        let app = AppSlot(slot: 1, isInstalled: true, isRunning: true, capacity: 0xF0000, name: "abc", version: "1")
        #expect(Event(Data([0x85, 1, 3, 0, 0, 0x0F, 0, 3, 97, 98, 99, 1, 49])) == .app(app))
    }

    @Test(arguments: [[], [0x80], [0x81, 1, 4], [0x82, 0, 0], [0x85, 1, 3, 0, 0, 0, 0, 9, 97], [0x99, 1]])
    func ignoresMalformedEvents(bytes: [UInt8]) {
        #expect(Event(Data(bytes)) == nil)
    }

    @Test func readsImages() throws {
        let image = SimulatedDevice.sampleImage
        #expect(image.chip == "ESP32")
        #expect(image.description?.name == "sample_app")
        #expect(image.description?.version == "1.0.0")
        #expect(image.description?.buildDate == "Dec 28 2026 09:30:00")
        #expect(image.description?.idfVersion == "v6.1.1")

        var other = image.data
        other[12] = 9
        other[32] = 0
        let bootloader = try AppImage(data: other)
        #expect(bootloader.chip == "ESP32-S3")
        #expect(bootloader.description == nil)

        #expect(throws: LoaderError.notAnAppImage) { try AppImage(data: Data("hello".utf8)) }
        #expect(throws: LoaderError.notAnAppImage) { try AppImage(data: Data()) }
    }
}
