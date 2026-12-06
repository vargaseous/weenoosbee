# Weenoosbee

Weenoosbee is a native macOS SwiftUI app that turns an official Windows 11 ISO into a bootable UEFI USB installation drive. It runs entirely on your Mac: it never downloads anything and never touches your Mac's internal disk.

## What it does

1. **Pick a Windows 11 ISO** — select an official ISO downloaded from Microsoft.
2. **Optionally verify SHA-256** — paste the hash Microsoft publishes for your ISO. If supplied, the app checks it before the USB drive is touched and refuses to proceed on a mismatch.
3. **Pick an external USB drive** — only whole, external, USB-attached disks are listed. You confirm the erase in a dialog.
4. **Erase and format** — the selected disk is erased and formatted as MBR / FAT32 (volume name `WIN11`) via `diskutil`, after macOS's administrator authorization prompt.
5. **Copy the setup files** — all files from the ISO are copied to the drive.
6. **Split a large WIM** — if `sources/install.wim` exceeds FAT32's 4 GB file limit, the app runs `wimlib-imagex split` to write `sources/install.swm` parts, which Windows Setup recognizes automatically.

Before erasing, the app validates the ISO structure (`setup.exe`, `efi/boot/bootx64.efi`, `sources/install.wim` or `install.esd`), re-checks that the selected disk is still an external USB disk, and checks that the drive is large enough (at least 8 GB, and larger than the ISO contents).

> **Warning:** all data on the selected USB drive is permanently erased.

## Requirements

- macOS 13 (Ventura) or newer
- A Swift 5.10+ toolchain to build (Xcode 15.3+ or a swift.org toolchain)
- [wimlib](https://wimlib.net/) — only needed for ISOs whose `sources/install.wim` is larger than 4 GB:

  ```sh
  brew install wimlib
  ```

  The app looks for `wimlib-imagex` in `/opt/homebrew/bin` and `/usr/local/bin`, and checks for it before erasing the drive. ISOs with a smaller `install.wim` or an `install.esd` do not need wimlib.

## Build and run

```sh
swift build -c release
.build/release/Weenoosbee
```

Alternatively, open `Package.swift` in Xcode and run the **Weenoosbee** scheme.

To assemble a standalone app bundle for local use (unsigned, development only):

```sh
sh scripts/build-app.sh   # creates dist/Weenoosbee.app
```

The erase step uses macOS's administrator authorization prompt; copying and WIM splitting run as the signed-in user.

## Project layout

```
Package.swift                     Swift package manifest (macOS 13+, executable target)
Sources/Weenoosbee/
  WeenoosbeeApp.swift             App entry point (@main, main window)
  ContentView.swift               SwiftUI UI: ISO picker, hash field, disk picker, status
  WriterModel.swift               UI state and orchestration (@MainActor)
  USBWriter.swift                 Disk discovery, SHA-256 check, erase/format, copy, WIM split
Resources/Info.plist              Bundle metadata used by scripts/build-app.sh
scripts/build-app.sh              Builds the release binary and assembles dist/Weenoosbee.app
LICENSE                           MIT
```

## Scope

This creates FAT32 UEFI installation media for Windows PCs. It does not install Windows on the Mac, does not download an ISO, and does not support legacy BIOS boot. The ISO hash is supplied by you because Microsoft publishes different values for different releases and languages.

Microsoft's [USB installation guidance](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/install-windows-from-a-usb-flash-drive?view=windows-11) documents the FAT32 layout and split-WIM procedure this app follows.

## License

MIT License — see [LICENSE](LICENSE). Copyright (c) 2026 Joshua Vargas.
