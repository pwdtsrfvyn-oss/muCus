import Foundation
import AppKit

// Injectable boundaries keep state-machine tests entirely away from disks and sudo.
struct Services {
    var catalog: () throws -> [MacOSInstaller]
    var volumes: () throws -> [USBVolume]
    var verify: (URL) throws -> Void
    var download: (MacOSInstaller, @escaping (String) async -> Void) async throws -> (URL, String)
    var checkAccess: (USBVolume, @escaping (String) async -> Void) async throws -> String = { target, progress in
        try verifyUserVolumeAccess(target)
        return try await runAuthorized("/bin/bash -c " + shellQuote("set -e; " + volumeAccessCommand(target) + "; printf 'USB access check passed. No files were changed.\\n'"), onOutput: progress)
    }
    var create: (USBVolume, URL, @escaping (String) async -> Void) async throws -> String
    var writeISO: (USBVolume, VerifiedISO, @escaping (String) async -> Void) async throws -> String = { _, _, _ in
        throw NSError(domain: "muCus", code: 11, userInfo: [NSLocalizedDescriptionKey: "Linux ISO writing is unavailable."])
    }

    static let live = Services(
        catalog: liveInstallerCatalog,
        volumes: usbVolumes,
        verify: verifyAppleInstaller,
        download: { selection, progress in
            let output = try await runStreaming("/usr/sbin/softwareupdate", ["--fetch-full-installer", "--full-installer-version", selection.version], onOutput: progress)
            return (selection.applicationURL, String(decoding: output, as: UTF8.self))
        },
        create: { target, app, progress in
            guard try usbVolumes().contains(target) else {
                throw NSError(domain: "muCus", code: 1, userInfo: [NSLocalizedDescriptionKey: "USB identity changed. Refresh and select again."])
            }
            try verifyAppleInstaller(app)
            try verifyUSBMinimumCapacity(target, installer: app)
            let command = mediaCommand(target, app)
            return try await runAuthorized(command, onOutput: progress)
        },
        writeISO: { target, iso, progress in
            guard try usbVolumes().contains(target) else {
                throw NSError(domain: "muCus", code: 1, userInfo: [NSLocalizedDescriptionKey: "USB identity changed. Refresh and select again."])
            }
            guard target.diskSize >= iso.size else {
                throw NSError(domain: "muCus", code: 10, userInfo: [NSLocalizedDescriptionKey: "The ISO is larger than the selected USB drive. Choose a drive with more capacity."])
            }
            guard try LinuxDownload.verify(iso.url, expected: iso.checksum) == iso.size else {
                throw NSError(domain: "muCus", code: 12, userInfo: [NSLocalizedDescriptionKey: "ISO size changed after download. Download and verify it again."])
            }
            // Raw ISO imaging only uses the verified ISO file and the physical
            // disk device. Accessing target.path here would trigger removable-
            // volume privacy prompts without contributing to USB validation.
            let command = try isoMediaCommand(target, iso)
            return try await runAuthorized(command, onOutput: progress)
        }
    )
}

// Authenticate the signed-in administrator through sudo without routing the
// command through AppleScript's separate authorization process.
@MainActor
private func administratorInput() throws -> Data {
    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    let alert = NSAlert()
    alert.messageText = "Administrator authorization"
    alert.informativeText = "Enter your Mac login password to authorize the selected USB operation."
    alert.accessoryView = field
    alert.addButton(withTitle: "Authorize")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    defer { field.stringValue = "" }
    guard alert.runModal() == .alertFirstButtonReturn else { throw CancellationError() }
    let password = field.stringValue
    guard !password.isEmpty, !password.contains(where: { $0.isNewline }), password.utf8.count <= 1024 else {
        throw NSError(domain: "muCus", code: 9, userInfo: [NSLocalizedDescriptionKey: "Enter a valid administrator password."])
    }
    return Data((password + "\n").utf8)
}

private func runAuthorized(_ command: String, onOutput: (String) async -> Void) async throws -> String {
    let input = try await administratorInput()
    return try await runWithLiveLog(command, execute: { wrapped in
        try run("/usr/bin/sudo", ["-k", "-S", "-p", "", "--", "/bin/bash", "-c",
                                    "exec </dev/null; exec " + wrapped], input: input)
    }, onOutput: onOutput)
}

func verifyISOOnUSB(_ target: USBVolume, _ iso: VerifiedISO, onOutput: (String) async -> Void) async throws -> String {
    guard try usbVolumes().contains(target), iso.size <= target.diskSize,
          try LinuxDownload.verify(iso.url, expected: iso.checksum) == iso.size else {
        throw UbuntuDownloadError("The USB or verified ISO changed. Select it again.")
    }
    return try await runAuthorized(isoVerificationCommand(target, iso), onOutput: onOutput)
}
