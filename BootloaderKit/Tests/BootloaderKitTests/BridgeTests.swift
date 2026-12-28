#if os(macOS) || os(Linux)
import Foundation
import Testing

@testable import BootloaderKit

/// Runs the loader against the real C++ protocol code of esp_bootloader, over a link that loses packets.
/// Build test/host in that repository and set SESSION_BRIDGE to the path of its session_bridge program.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SESSION_BRIDGE"] != nil))
struct BridgeTests {
    private static let image: AppImage = {
        var random = SeededGenerator(state: 7)
        var data = SimulatedDevice.sampleImage.data.prefix(256)
        data += Data((0..<99_744).map { _ in UInt8.random(in: 0...255, using: &random) })
        return try! AppImage(data: Data(data))
    }()

    @Test(arguments: [(512, 0), (20, 0), (244, 0.02), (512, 0.1)])
    func installs(maximumDataLength: Int, loss: Double) async throws {
        let link = try BridgeLink(maximumDataLength: maximumDataLength, loss: loss)
        defer { link.close() }
        try await link.loader.install(Self.image, slot: 1)
        #expect(await link.installedHash() == fnv1a(Self.image.data))
        let apps = try await link.loader.list()
        #expect(apps.map(\.isInstalled) == [true, true, false])
        #expect(apps[0].isRunning)
        #expect(apps[1].name == "app1")
        #expect(apps[1].version == "1.0")
        try await link.loader.launch(slot: 1)
    }

    @Test func reportsDeviceErrors() async throws {
        let link = try BridgeLink(maximumDataLength: 512, loss: 0)
        defer { link.close() }
        await #expect(throws: LoaderError.device(code: 0x103)) { try await link.loader.install(Self.image, slot: 0) }
        let large = try AppImage(data: Self.image.data + Data(count: 256 * 1024))
        await #expect(throws: LoaderError.device(code: 0x104)) { try await link.loader.install(large, slot: 1) }
        await #expect(throws: LoaderError.device(code: 0x105)) { try await link.loader.remove(slot: 9) }
    }

    @Test func cancelsAnInstall() async throws {
        let link = try BridgeLink(maximumDataLength: 20, loss: 0)
        defer { link.close() }
        var install: Task<Void, any Error>?
        install = Task {
            try await link.loader.install(Self.image, slot: 1) { if $0 > 10_000 { install?.cancel() } }
        }
        await #expect(throws: CancellationError.self) { try await install?.value }
        #expect(try await link.loader.list()[1].isInstalled == false)
        try await link.loader.install(Self.image, slot: 1)
        #expect(await link.installedHash() == fnv1a(Self.image.data))
    }

    @Test func givesUpWhenNothingArrives() async throws {
        let link = try BridgeLink(maximumDataLength: 512, loss: 1)
        defer { link.close() }
        await #expect(throws: LoaderError.noAnswer) { try await link.loader.install(Self.image, slot: 1) }
    }
}

private func fnv1a(_ data: Data) -> UInt32 {
    data.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {  // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Every message to and from the bridge is a kind byte, a 16-bit length and the body.
@MainActor
private final class BridgeLink: DeviceLink {
    let maximumDataLength: Int
    private(set) var loader: AppLoader!
    private let loss: Double
    private var random = SeededGenerator(state: 1)
    private let process = Process()
    private let input = Pipe()
    private var hashReader: CheckedContinuation<UInt32, Never>?

    init(maximumDataLength: Int, loss: Double) throws {
        self.maximumDataLength = maximumDataLength
        self.loss = loss
        loader = AppLoader(link: self, progressTimeout: .milliseconds(50))

        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SESSION_BRIDGE"]!)
        process.standardInput = input
        process.standardOutput = output
        try process.run()

        let (messages, continuation) = AsyncStream.makeStream(of: (UInt8, Data).self)
        let handle = output.fileHandleForReading
        Thread.detachNewThread {
            while let header = try? handle.read(upToCount: 3), header.count == 3 {
                let length = Int(header[1]) | Int(header[2]) << 8
                guard let body = try? handle.read(upToCount: length) else { break }
                continuation.yield((header[0], body))
            }
            continuation.finish()
        }
        Task { [weak self] in
            for await (kind, body) in messages {
                self?.receive(kind, body)
            }
        }
    }

    func close() {
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    func writeControl(_ data: Data) async throws {
        try write("C", data)
    }

    func writeData(_ data: Data) async throws {
        #expect(data.count <= maximumDataLength)
        if !isLost() {
            try write("D", data)
        }
    }

    func installedHash() async -> UInt32 {
        await withCheckedContinuation { continuation in
            hashReader = continuation
            try? write("H", Data())
        }
    }

    private func receive(_ kind: UInt8, _ body: Data) {
        if kind == UInt8(ascii: "H") {
            var reader = ByteReader(body)
            hashReader?.resume(returning: reader.readUInt32() ?? 0)
            hashReader = nil
        } else if ![0x83, 0x84].contains(body.first) || !isLost() {
            // Acknowledgements and gap reports may be lost as well.
            loader.receive(body)
        }
    }

    private func isLost() -> Bool {
        Double.random(in: 0..<1, using: &random) < loss
    }

    private func write(_ kind: Unicode.Scalar, _ data: Data) throws {
        let header = Data([UInt8(ascii: kind), UInt8(data.count & 0xFF), UInt8(data.count >> 8)])
        try input.fileHandleForWriting.write(contentsOf: header + data)
    }
}
#endif
