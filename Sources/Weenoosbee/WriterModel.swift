import Foundation

@MainActor
final class WriterModel: ObservableObject {
    @Published var isoURL: URL?
    @Published var expectedHash = ""
    @Published var disks: [USBDisk] = []
    @Published var selectedDiskID = ""
    @Published var status = "Choose a Windows 11 ISO and a USB flash drive."
    @Published var isBusy = false
    @Published var hasError = false

    var canStart: Bool { isoURL != nil && !selectedDiskID.isEmpty && !isBusy }

    func refreshDisks() {
        guard !isBusy else { return }
        status = "Looking for USB drives…"
        hasError = false
        Task {
            do {
                let found = try await Task.detached { try USBWriter.availableDisks() }.value
                disks = found
                if !found.contains(where: { $0.id == selectedDiskID }) { selectedDiskID = "" }
                status = found.isEmpty ? "No external USB disks found." : "Select the flash drive to erase."
            } catch {
                hasError = true
                status = error.localizedDescription
            }
        }
    }

    func createUSB() {
        guard let isoURL, !selectedDiskID.isEmpty, !isBusy else { return }
        let diskID = selectedDiskID
        let hash = expectedHash
        let owner = self
        isBusy = true
        hasError = false
        status = "Preparing…"
        let access = isoURL.startAccessingSecurityScopedResource()
        Task {
            defer {
                if access { isoURL.stopAccessingSecurityScopedResource() }
                isBusy = false
            }
            do {
                try await Task.detached {
                    try USBWriter.create(iso: isoURL, diskID: diskID, expectedHash: hash) { message in
                        Task { @MainActor in owner.status = message }
                    }
                }.value
                status = "USB installer is ready. Eject the drive before removing it."
            } catch {
                hasError = true
                status = error.localizedDescription
            }
        }
    }
}
