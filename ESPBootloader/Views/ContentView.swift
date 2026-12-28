import BootloaderKit
import SwiftUI

struct ContentView: View {
    enum Selection: Hashable {
        case bluetooth(UUID)
        case demo
    }

    @Environment(BluetoothCentral.self) private var central
    @State private var selection: Selection?
    @State private var demoDevice = SimulatedDevice(bytesPerSecond: 60_000)

    var body: some View {
        NavigationSplitView {
            DeviceListView(selection: $selection)
                .disabled(central.isInstalling)
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
                #endif
        } detail: {
            NavigationStack {
                detail
            }
        }
        .onChange(of: selection) {
            if case .bluetooth(let id) = selection {
                central.selectedDevice = id
            } else {
                central.selectedDevice = nil
            }
        }
        .task {
            await central.removeOutOfRangeDevices()
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .demo:
            DeviceView(name: "Demo Device", isDemo: true) { DemoConnection(device: demoDevice) }
                .id(Selection.demo)
        case .bluetooth(let id):
            if let device = central.devices.first(where: { $0.id == id }) {
                DeviceView(name: device.name, isDemo: false) { central.connection(to: device) }
                    .id(Selection.bluetooth(id))
            } else {
                noSelection
            }
        case nil:
            noSelection
        }
    }

    private var noSelection: some View {
        ContentUnavailableView("Choose a Device", systemImage: "cpu", description: Text("Its apps appear here."))
    }
}
