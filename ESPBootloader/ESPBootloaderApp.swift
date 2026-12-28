import SwiftUI

@main
struct ESPBootloaderApp: App {
    @State private var central = BluetoothCentral()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(central)
        }
        #if os(macOS)
        .defaultSize(width: 760, height: 520)
        #endif
    }
}
