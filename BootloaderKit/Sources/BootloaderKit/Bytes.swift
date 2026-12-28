import Foundation

extension Data {
    init(littleEndian value: UInt32) {
        self.init((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }
}

/// Reads fields from the front of a message. Every read returns nil once the message is too short.
struct ByteReader {
    private var rest: Data

    init(_ data: Data) {
        rest = data
    }

    mutating func read(_ count: Int) -> Data? {
        guard rest.count >= count else { return nil }
        defer { rest = rest.dropFirst(count) }
        return rest.prefix(count)
    }

    mutating func readByte() -> UInt8? {
        read(1)?.first
    }

    mutating func readUInt16() -> UInt16? {
        read(2)?.reversed().reduce(0) { $0 << 8 | UInt16($1) }
    }

    mutating func readUInt32() -> UInt32? {
        read(4)?.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// Text with its length in the byte before it.
    mutating func readString() -> String? {
        guard let count = readByte(), let bytes = read(Int(count)) else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Text in a field of fixed size, ended by a zero when it is shorter.
    mutating func readString(paddedTo count: Int) -> String? {
        guard let bytes = read(count) else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
