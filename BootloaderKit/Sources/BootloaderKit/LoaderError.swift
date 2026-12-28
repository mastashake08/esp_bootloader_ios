import Foundation

public enum LoaderError: Error, Equatable {
    case notAnAppImage
    /// The device refused a command, with an `esp_err_t`.
    case device(code: UInt32)
    case noAnswer
    case disconnected
}

extension LoaderError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notAnAppImage:
            "This is not an ESP app image. Choose the .bin file from the app's build directory."
        case .device(let code):
            Self.deviceErrors[code] ?? "The device reported error 0x\(String(code, radix: 16))."
        case .noAnswer:
            "The device stopped responding."
        case .disconnected:
            "The connection to the device was lost."
        }
    }

    private static let deviceErrors: [UInt32: String] = [
        0x101: "The device is out of memory.",
        0x102: "The device did not understand the request.",
        0x103: "The device can't do that now. The app may be running or selected to start.",
        0x104: "The app is larger than the slot.",
        0x105: "The device has no app or no slot there.",
        0x1503: "This is not a valid app image for this device. Check that it was built for the right chip.",
        0x1506: "The running app has not confirmed yet that it works.",
    ]
}
