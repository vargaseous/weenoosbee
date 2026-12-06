import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = WriterModel()
    @State private var showingISOImporter = false
    @State private var showingEraseConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.fill.badge.plus")
                    .font(.system(size: 32))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading) {
                    Text("Windows 11 USB Creator").font(.title2.bold())
                    Text("Create UEFI installation media from an official ISO")
                        .foregroundStyle(.secondary)
                }
            }

            GroupBox("1. Windows 11 ISO") {
                HStack {
                    Text(model.isoURL?.lastPathComponent ?? "No ISO selected")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose ISO…") { showingISOImporter = true }
                        .disabled(model.isBusy)
                }
                .padding(8)
            }

            GroupBox("2. Verify SHA-256 (optional)") {
                VStack(alignment: .leading, spacing: 7) {
                    TextField("Paste the SHA-256 hash supplied by Microsoft", text: $model.expectedHash)
                        .textFieldStyle(.roundedBorder)
                        .disabled(model.isBusy)
                    Text("If supplied, the ISO is checked before the USB drive is erased.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            GroupBox("3. USB flash drive") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Drive", selection: $model.selectedDiskID) {
                            Text("Select a USB drive").tag("")
                            ForEach(model.disks) { disk in
                                Text("\(disk.name) — \(disk.sizeDescription) (\(disk.id))")
                                    .tag(disk.id)
                            }
                        }
                        .disabled(model.isBusy)
                        Button {
                            model.refreshDisks()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("Refresh USB drives")
                        .disabled(model.isBusy)
                    }
                    Text("The selected drive will be completely erased. Only external USB disks are listed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            HStack {
                Button("Create USB") { showingEraseConfirmation = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
                if model.isBusy {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }

            Text(model.status)
                .foregroundStyle(model.hasError ? .red : .secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(24)
        .fileImporter(isPresented: $showingISOImporter, allowedContentTypes: [.isoImage, .data]) { result in
            if case .success(let url) = result { model.isoURL = url }
        }
        .alert("Erase selected USB drive?", isPresented: $showingEraseConfirmation) {
            Button("Erase and Create", role: .destructive) { model.createUSB() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("All data on \(model.selectedDiskID) will be permanently deleted. Confirm that this is the intended flash drive.")
        }
        .onAppear { model.refreshDisks() }
    }
}

private extension UTType {
    static let isoImage = UTType(filenameExtension: "iso") ?? .data
}
