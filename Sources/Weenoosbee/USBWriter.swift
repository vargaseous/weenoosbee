import CryptoKit
import Foundation

struct USBDisk: Identifiable, Sendable {
    let id: String
    let name: String
    let size: Int64

    var sizeDescription: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
}

enum WriterError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

enum USBWriter {
    private static let diskutil = "/usr/sbin/diskutil"
    private static let hdiutil = "/usr/bin/hdiutil"
    private static let fat32MaximumFileSize: Int64 = 4_294_967_295

    static func availableDisks() throws -> [USBDisk] {
        let output = try run(diskutil, ["list", "-plist", "external", "physical"])
        let list = try plist(output)
        let entries = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let id = entry["DeviceIdentifier"] as? String,
                  let info = try? diskInfo(id),
                  isSafeUSB(id: id, info: info) else { return nil }
            let size = (info["TotalSize"] as? NSNumber)?.int64Value ?? 0
            let name = (info["MediaName"] as? String) ?? "USB drive"
            return USBDisk(id: id, name: name, size: size)
        }
        .sorted { $0.id < $1.id }
    }

    static func create(
        iso: URL,
        diskID: String,
        expectedHash: String,
        progress: @escaping @Sendable (String) -> Void
    ) throws {
        guard iso.isFileURL, iso.pathExtension.lowercased() == "iso" else {
            throw WriterError.message("Choose a local .iso file.")
        }
        let suppliedHash = expectedHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !suppliedHash.isEmpty {
            guard suppliedHash.count == 64,
                  suppliedHash.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdef").contains($0) }) else {
                throw WriterError.message("The SHA-256 value must be 64 hexadecimal characters.")
            }
            progress("Checking ISO SHA-256…")
            let actual = try sha256(iso)
            guard actual == suppliedHash else {
                throw WriterError.message("ISO SHA-256 does not match Microsoft's value. The USB drive was not erased. Computed: \(actual)")
            }
        }

        progress("Mounting ISO and inspecting files…")
        let mount = try mountISO(iso)
        defer { _ = try? run(hdiutil, ["detach", mount.path]) }

        guard file(at: mount, components: ["setup.exe"]) != nil,
              file(at: mount, components: ["efi", "boot", "bootx64.efi"]) != nil,
              let sources = file(at: mount, components: ["sources"]) else {
            throw WriterError.message("This ISO does not contain the expected Windows setup and UEFI boot files.")
        }
        let wim = file(at: sources, components: ["install.wim"])
        let esd = file(at: sources, components: ["install.esd"])
        guard wim != nil || esd != nil else {
            throw WriterError.message("The ISO has neither sources/install.wim nor sources/install.esd.")
        }
        let oversizedWIM = try wim.flatMap { try fileSize($0) > fat32MaximumFileSize ? $0 : nil }
        let splitter = oversizedWIM == nil ? nil : findWIMLib()
        if oversizedWIM != nil && splitter == nil {
            throw WriterError.message("This ISO needs wimlib to split install.wim. Install it with: brew install wimlib")
        }

        let files = try regularFiles(in: mount)
        let totalBytes = try files.reduce(Int64(0)) { partial, url in
            let size = try fileSize(url)
            if size > fat32MaximumFileSize && url != oversizedWIM {
                throw WriterError.message("\(url.lastPathComponent) is too large for FAT32.")
            }
            return partial + size
        }
        guard let selected = try availableDisks().first(where: { $0.id == diskID }) else {
            throw WriterError.message("The selected disk is no longer an external USB drive.")
        }
        guard selected.size >= max(8_000_000_000, totalBytes + 500_000_000) else {
            throw WriterError.message("The selected USB drive is too small for this ISO.")
        }

        // Recheck immediately before requesting the destructive operation.
        guard isSafeUSB(id: diskID, info: try diskInfo(diskID)) else {
            throw WriterError.message("The selected disk changed. Refresh the drive list and try again.")
        }
        progress("Erasing \(diskID) as FAT32… macOS may request administrator access.")
        try eraseDisk(diskID)
        let destination = try volumeMountPoint(on: diskID)
        progress("Copying Windows setup files…")
        let manager = FileManager.default
        for source in files {
            if source == oversizedWIM { continue }
            let relative = String(source.path.dropFirst(mount.path.count + 1))
            let target = destination.appendingPathComponent(relative)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: source, to: target)
        }
        if let oversizedWIM, let splitter {
            progress("Splitting install.wim into FAT32-sized parts…")
            let target = destination.appendingPathComponent("sources/install.swm")
            _ = try run(splitter, ["split", oversizedWIM.path, target.path, "3800"])
        }
        progress("Finishing writes…")
        _ = try run("/bin/sync", [])
    }

    private static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 8 * 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            digest.update(data: chunk)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func mountISO(_ url: URL) throws -> URL {
        let result = try run(hdiutil, ["attach", "-readonly", "-nobrowse", "-plist", url.path])
        let info = try plist(result)
        let entities = info["system-entities"] as? [[String: Any]] ?? []
        guard let path = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw WriterError.message("macOS could not mount the ISO.")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func file(at root: URL, components: [String]) -> URL? {
        var current = root
        for name in components {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: current, includingPropertiesForKeys: nil, options: []
            ), let match = children.first(where: { $0.lastPathComponent.lowercased() == name.lowercased() }) else {
                return nil
            }
            current = match
        }
        return current
    }

    private static func regularFiles(in root: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey], options: []
        ) else { throw WriterError.message("Could not read the mounted ISO.") }
        var files: [URL] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
            if values.isRegularFile == true { files.append(url) }
        }
        return files
    }

    private static func fileSize(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else {
            throw WriterError.message("Could not determine the size of \(url.lastPathComponent).")
        }
        return Int64(size)
    }

    private static func findWIMLib() -> String? {
        ["/opt/homebrew/bin/wimlib-imagex", "/usr/local/bin/wimlib-imagex"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    private static func diskInfo(_ id: String) throws -> [String: Any] {
        try plist(run(diskutil, ["info", "-plist", "/dev/\(id)"]))
    }

    private static func isSafeUSB(id: String, info: [String: Any]) -> Bool {
        guard id.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil,
              info["DeviceIdentifier"] as? String == id,
              info["WholeDisk"] as? Bool == true,
              info["Internal"] as? Bool == false else { return false }
        let bus = (info["BusProtocol"] as? String ?? "").lowercased()
        return bus == "usb"
    }

    private static func eraseDisk(_ id: String) throws {
        // The disk identifier is regex validated above; no user text enters the shell command.
        let command = "\(diskutil) eraseDisk MS-DOS WIN11 MBRFormat /dev/\(id)"
        _ = try run("/usr/bin/osascript", ["-e", "do shell script \"\(command)\" with administrator privileges"])
    }

    private static func volumeMountPoint(on id: String) throws -> URL {
        let list = try plist(run(diskutil, ["list", "-plist", "/dev/\(id)"]))
        let disks = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        for disk in disks where disk["DeviceIdentifier"] as? String == id {
            let parts = disk["Partitions"] as? [[String: Any]] ?? []
            for part in parts {
                if let partitionID = part["DeviceIdentifier"] as? String {
                    let info = try diskInfo(partitionID)
                    guard info["VolumeName"] as? String == "WIN11",
                          let path = info["MountPoint"] as? String else { continue }
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
            }
        }
        throw WriterError.message("The USB drive was erased, but its new volume could not be found.")
    }

    private static func plist(_ data: Data) throws -> [String: Any] {
        guard let result = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw WriterError.message("macOS returned an unreadable disk or ISO description.")
        }
        return result
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let combined = errorData.isEmpty ? data : errorData
            let detail = String(data: combined, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw WriterError.message(detail.isEmpty ? "\(URL(fileURLWithPath: executable).lastPathComponent) failed." : detail)
        }
        return data
    }
}
