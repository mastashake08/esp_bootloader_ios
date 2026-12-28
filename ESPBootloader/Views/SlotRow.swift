import BootloaderKit
import SwiftUI

struct SlotRow: View {
    let app: AppSlot
    let installation: DeviceSession.Installation?
    let isDemo: Bool
    let start: () -> Void
    let chooseFile: () -> Void
    let useSample: () -> Void
    let remove: () -> Void
    let cancel: () -> Void

    var body: some View {
        Group {
            if let installation {
                progress(installation)
            } else {
                HStack(spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.isInstalled ? app.displayName : "Empty")
                            .foregroundStyle(app.isInstalled ? .primary : .secondary)
                        Text(details)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    actions
                }
            }
        }
        .padding(.vertical, 4)
        .buttonStyle(.bordered)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slot-\(app.slot)")
    }

    private var icon: some View {
        Image(systemName: app.isInstalled ? "app.fill" : "app.dashed")
            .font(.title)
            .foregroundStyle(app.isInstalled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .accessibilityHidden(true)
    }

    private var details: String {
        let slot = "Slot \(app.slot)"
        if app.isRunning {
            return "\(slot) · Running"
        }
        if app.isInstalled {
            return app.version.isEmpty ? slot : "\(slot) · Version \(app.version)"
        }
        return "\(slot) · Up to \(app.capacity.formatted(.byteCount(style: .memory)))"
    }

    @ViewBuilder private var actions: some View {
        if app.isInstalled {
            Button("Start", action: start)
                .disabled(app.isRunning)
            Menu {
                installButtons(title: "Replace…")
                Divider()
                Button("Remove…", systemImage: "trash", role: .destructive, action: remove)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(app.isRunning)
        } else if isDemo {
            Menu("Install") {
                installButtons(title: "Choose File…")
            }
            .menuStyle(.button)
            .fixedSize()
        } else {
            Button("Install…", action: chooseFile)
        }
    }

    @ViewBuilder private func installButtons(title: LocalizedStringKey) -> some View {
        Button(title, systemImage: "doc", action: chooseFile)
        if isDemo {
            Button("Use Sample App", systemImage: "shippingbox", action: useSample)
        }
    }

    private func progress(_ installation: DeviceSession.Installation) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Installing \(installation.name)")
                ProgressView(value: Double(installation.received), total: Double(installation.size))
                Text(status(installation))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Button("Cancel", action: cancel)
        }
    }

    private func status(_ installation: DeviceSession.Installation) -> String {
        if installation.received == installation.size {
            return "Checking the app"
        }
        let received = installation.received.formatted(.byteCount(style: .memory))
        return "\(received) of \(installation.size.formatted(.byteCount(style: .memory)))"
    }
}
