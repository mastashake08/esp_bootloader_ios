import BootloaderKit
import SwiftUI

/// An app that the person picked, and the slot it would go in.
struct InstallCandidate: Identifiable {
    let id = UUID()
    let image: AppImage
    let fileName: String
    let target: AppSlot

    var name: String {
        guard let name = image.description?.name, !name.isEmpty else { return fileName }
        return name
    }

    var fits: Bool { image.data.count <= target.capacity }
}

/// Shows what is in the file before anything is sent.
struct InstallView: View {
    let candidate: InstallCandidate
    let install: (_ startAfterwards: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var startAfterwards = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name", value: candidate.name)
                    if let description = candidate.image.description {
                        // Some build systems leave these empty.
                        row("Version", description.version)
                        row("Built", description.buildDate)
                        row("ESP-IDF", description.idfVersion)
                    }
                    LabeledContent("Chip", value: candidate.image.chip)
                    LabeledContent("Size", value: candidate.image.data.count.formatted(.byteCount(style: .memory)))
                }
                if !warnings.isEmpty {
                    Section {
                        ForEach(warnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle")
                        }
                    }
                }
                Section {
                    Toggle("Start after installing", isOn: $startAfterwards)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Install in Slot \(candidate.target.slot)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Install") {
                        install(startAfterwards)
                        dismiss()
                    }
                    .disabled(!candidate.fits)
                    .accessibilityIdentifier("confirm-install")
                }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 440)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    @ViewBuilder private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        if !value.isEmpty {
            LabeledContent(title, value: value)
        }
    }

    private var warnings: [String] {
        var warnings: [String] = []
        if !candidate.fits {
            let capacity = candidate.target.capacity.formatted(.byteCount(style: .memory))
            warnings.append("This app is too large. The slot holds up to \(capacity).")
        }
        if candidate.image.description == nil {
            warnings.append("This file does not say which app it is. It may be a bootloader instead of an app.")
        }
        if candidate.target.isInstalled {
            warnings.append("This replaces \(candidate.target.displayName).")
        }
        return warnings
    }
}
