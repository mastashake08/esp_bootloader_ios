import Foundation

/// An app image: the .bin file that ESP-IDF puts in a project's build directory.
public struct AppImage: Equatable, Sendable {
    /// What the app says about itself.
    public struct Description: Equatable, Sendable {
        public let name: String
        public let version: String
        public let buildDate: String
        public let idfVersion: String
    }

    public let data: Data
    /// The chip that the app was built for, such as "ESP32-S3".
    public let chip: String
    /// Nil for an image without a description, which is most likely a bootloader and not an app.
    public let description: Description?

    private static let imageMagic: UInt8 = 0xE9
    private static let descriptionMagic: UInt32 = 0xABCD_5432
    private static let chipOffset = 12
    /// After the image header (24 bytes) and the header of the first segment (8 bytes).
    private static let descriptionOffset = 32

    public init(data: Data) throws(LoaderError) {
        guard data.first == Self.imageMagic, data.count > Self.descriptionOffset else { throw .notAnAppImage }
        self.data = data

        var header = ByteReader(data.dropFirst(Self.chipOffset))
        let chipID = header.readUInt16() ?? 0
        chip = Self.chipNames[chipID] ?? "unknown chip \(chipID)"
        description = Self.readDescription(data.dropFirst(Self.descriptionOffset))
    }

    private static func readDescription(_ data: Data) -> Description? {
        var reader = ByteReader(data)
        guard reader.readUInt32() == descriptionMagic,
            reader.read(12) != nil,  // security version and reserved
            let version = reader.readString(paddedTo: 32),
            let name = reader.readString(paddedTo: 32),
            let time = reader.readString(paddedTo: 16),
            let date = reader.readString(paddedTo: 16),
            let idfVersion = reader.readString(paddedTo: 32)
        else { return nil }
        let buildDate = [date, time].filter { !$0.isEmpty }.joined(separator: " ")
        return Description(name: name, version: version, buildDate: buildDate, idfVersion: idfVersion)
    }

    /// `esp_chip_id_t` in ESP-IDF.
    private static let chipNames: [UInt16: String] = [
        0: "ESP32", 2: "ESP32-S2", 5: "ESP32-C3", 9: "ESP32-S3", 12: "ESP32-C2", 13: "ESP32-C6",
        16: "ESP32-H2", 18: "ESP32-P4", 20: "ESP32-C61", 23: "ESP32-C5",
    ]
}
