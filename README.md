# muCus

Native macOS utility for downloading official macOS installers and creating bootable macOS and Linux USB media.

![muCus setup window](docs/images/mucus-setup.png)

## Features

- Browse Apple’s live macOS installer catalog and download full installers.
- Create macOS boot media with Apple’s createinstallmedia tool.
- Download Ubuntu LTS and Proxmox VE 9.3-1 images, verify checksums, and write them to USB with read-back verification.
- Review the target disk and confirm before destructive writes; follow progress in the app.

## Requirements

- macOS 13 Ventura or later.
- Apple Silicon or Intel Mac. Universal packaging is verified by the build script.
- Xcode Command Line Tools for source builds; an internet connection and a backed-up USB drive for use.

## Build

Run ./scripts/test.sh and ./scripts/build-release.sh. See docs/RELEASING.md for signing and notarization configuration. Unsigned builds are not notarized. No installer release is published here.

## Safety and security

USB creation erases the selected destination. Back up the entire drive first and review the target name, capacity, and identifier in the app. Both macOS and Linux writes require explicit confirmation and administrator authorization. Read SECURITY.md for details.

## License

MIT. See LICENSE, CHANGELOG.md, CONTRIBUTING.md, and ACKNOWLEDGMENTS.md.
