import SwiftUI

struct DeviceListView: View {
    @Environment(BluetoothCentral.self) private var central
    @Binding var selection: ContentView.Selection?

    var body: some View {
        List(selection: $selection) {
            Section("Nearby") {
                ForEach(central.devices) { device in
                    NavigationLink(value: ContentView.Selection.bluetooth(device.id)) {
                        DeviceRow(name: device.name, signalStrength: device.signalStrength)
                    }
                }
                if central.devices.isEmpty {
                    status
                }
            }
            Section {
                NavigationLink(value: ContentView.Selection.demo) {
                    Label("Demo Device", systemImage: "play.circle")
                }
                .accessibilityIdentifier("demo-device")
            } header: {
                Text("Without hardware")
            } footer: {
                Text("A simulated device, to see how the app works.")
            }
        }
        .navigationTitle("Devices")
    }

    @ViewBuilder private var status: some View {
        switch central.state {
        case .poweredOn:
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("Looking for devices. Turn yours on and open its launcher.")
                    .foregroundStyle(.secondary)
            }
        case .poweredOff:
            Label("Bluetooth is off. Turn it on to find devices.", systemImage: "antenna.radiowaves.left.and.right.slash")
        case .unauthorized:
            VStack(alignment: .leading, spacing: 8) {
                Label("This app is not allowed to use Bluetooth.", systemImage: "lock")
                Link("Open Settings", destination: Self.settingsURL)
            }
        case .unsupported:
            Label("Bluetooth is not available here.", systemImage: "antenna.radiowaves.left.and.right.slash")
        default:
            ProgressView()
                .controlSize(.small)
        }
    }

    private static var settingsURL: URL {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!
        #else
        URL(string: UIApplication.openSettingsURLString)!
        #endif
    }
}

private struct DeviceRow: View {
    let name: String
    let signalStrength: Int

    var body: some View {
        HStack {
            Label(name, systemImage: "cpu")
            Spacer()
            Image(systemName: "wifi", variableValue: signal)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Signal \(Int(signal * 100)) percent")
        }
    }

    /// From -90 dBm, hardly usable, to -50 dBm, right next to it.
    private var signal: Double {
        min(max(Double(signalStrength + 90) / 40, 0.1), 1)
    }
}
