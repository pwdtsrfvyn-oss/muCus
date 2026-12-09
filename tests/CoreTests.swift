import Foundation

@main struct CoreTests {
    static func main() async throws {
        var updates: [String] = []
        _ = try await runStreaming("/bin/bash", ["-c", "printf 'Downloading: 1%%'; sleep 1; printf '\rDownloading: 100%%'"]) { updates.append($0) }
        precondition(updates.count >= 2 && updates.first!.contains("1%") && updates.last!.contains("100%"), "Progress must arrive before process completion")
        let diagnosticDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: diagnosticDirectory) }
        var imagingUpdates: [String] = []
        let imaging = try await runWithLiveLog("/bin/bash -c " + shellQuote("printf 'Copying to disk: 5%%'; sleep 1; printf '\rCopying to disk: 100%%'"), diagnosticDirectory: diagnosticDirectory, execute: { wrapped in
            try run("/bin/bash", ["-c", wrapped])
        }, onOutput: { imagingUpdates.append($0) })
        precondition(imagingUpdates.count >= 2 && imagingUpdates.contains(where: { $0.contains("5%") }) && imaging.contains("100%"), "Imaging log must stream before completion")
        var imagingFailed = false
        do {
            _ = try await runWithLiveLog("/bin/bash -c " + shellQuote("echo fixture-write-failed; exit 7"), diagnosticDirectory: diagnosticDirectory, execute: { wrapped in
                try run("/bin/bash", ["-c", wrapped])
            }, onOutput: { _ in })
        } catch {
            let log = (error as NSError).userInfo[diagnosticLogURLKey] as? URL
            imagingFailed = error.localizedDescription.contains("fixture-write-failed") && log != nil
            let saved = try String(contentsOf: log!, encoding: .utf8)
            precondition(saved.contains("fixture-write-failed"), "Real failure output must survive temporary cleanup")
        }
        precondition(imagingFailed, "Imaging failure must preserve live log diagnostics")
        if CommandLine.arguments.contains("--usb-list") {
            let volumes = try usbVolumes()
            precondition(!volumes.isEmpty, "Attached USB should be discovered")
            for volume in volumes { print("USB detected: \(volume.name) — \(volume.id) on \(volume.wholeDisk)") }
        }
        let clean = try run("/bin/bash", ["-c", "printf '<plist/>'; printf warning >&2"])
        precondition(String(decoding: clean, as: UTF8.self) == "<plist/>", "stderr must not corrupt plist stdout")
        var errorRecorded = false
        do { _ = try run("/bin/bash", ["-c", "printf failure-detail >&2; exit 3"]) }
        catch { errorRecorded = error.localizedDescription.contains("failure-detail") }
        precondition(errorRecorded, "Command failure must retain stderr diagnostics")
        let bounded = try await runStreaming("/usr/bin/head", ["-c", "1100000", "/dev/zero"]) { _ in }
        precondition(bounded.count == 1_048_576, "Download log memory must be bounded")
        var slowCopy = ImagingProgress()
        let imagingStart = slowCopy.startedAt
        slowCopy.update("Copying to disk: 0%...", at: imagingStart)
        precondition(slowCopy.displayEstimate(at: imagingStart.addingTimeInterval(60)) != nil)
        precondition(slowCopy.displayEstimate(at: imagingStart.addingTimeInterval(40 * 60)) == nil,
                     "An expired ETA must not leave a nearly full bar on an unconfirmed copy")
        let ubuntuVersion = try UbuntuRelease.latestVersion(in: "<h2>Ubuntu 26.04.1 LTS</h2><h2>Ubuntu 26.10</h2>")
        precondition(ubuntuVersion == "26.04.1")
        let ubuntu = UbuntuRelease(version: ubuntuVersion, architecture: .arm64)
        let hash = String(repeating: "a", count: 64)
        let extracted = try ubuntu.checksum(in: hash + " *" + ubuntu.filename)
        precondition(extracted == hash && ubuntu.directory.path.contains("/26.04/"))
        do {
            _ = try ubuntu.checksum(in: hash + " *ubuntu-26.04.1-desktop-amd64.iso")
            fatalError("An Ubuntu checksum for the wrong architecture must be rejected")
        } catch is UbuntuDownloadError {}
        let fixture = """
        Finding available software
        * Title: macOS Sequoia, Version: 15.8.3, Size: 15300076KiB, Build: 24H241, Deferred: NO
        * Title: macOS Sequoia, Version: 15.8.3, Size: 15300076KiB, Build: 24H241, Deferred: NO
        * Title: macOS Sonoma, Version: 14.8.9, Size: 13334756KiB, Build: 23J631, Deferred: NO
        * Title: macOS ../../bad, Version: 13.0, Size: 1KiB, Build: fake, Deferred: NO
        Unrelated warning or incomplete catalog line
        """
        let tiers = parseInstallerCatalog("""
        * Title: macOS Ventura, Version: 13.7.8, Size: 11919053KiB, Build: 22H730
        * Title: macOS 27 Golden Gate, Version: 27.2.1, Size: 17389262KiB, Build: 26B131
        * Title: macOS Unknown, Version: 28.0, Build: TEST
        """)
        precondition(tiers.count == 3)
        precondition(tiers[0].catalogSizeKiB == 11919053 && tiers[0].recommendedUSBLabel == "(16 GB USB recommended)")
        precondition(tiers[1].catalogSizeKiB == 17389262 && tiers[1].recommendedUSBLabel == "(32 GB USB recommended)")
        precondition(tiers[2].catalogSizeKiB == nil && tiers[2].recommendedUSBLabel.contains("size unavailable"))
        let parsed = parseInstallerCatalog(fixture)
        precondition(parsed.count == 2 && parsed[0].version == "15.8.3")
        precondition(parsed[0].applicationURL.path == "/Applications/Install macOS Sequoia.app")
        precondition(parseInstallerCatalog("No available installers").isEmpty)
        if CommandLine.arguments.contains("--live-catalog") {
            let live = try liveInstallerCatalog()
            print("LIVE: Apple returned \(live.count) full installers; first entry: \(live[0].label)")
        }
        if let index = CommandLine.arguments.firstIndex(of: "--installer"), index + 1 < CommandLine.arguments.count {
            let app = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            try verifyAppleInstaller(app)
            print("PASS: real Apple installer accepted: \(app.lastPathComponent)")
        }
        let tricky = ["plain", "a'b", "$(touch /tmp/should-not-run)", "`id`", "a\nb", "semi; colon", "\\\"$HOME"]
        for value in tricky {
            let data = try run("/bin/bash", ["-c", "printf '%s' " + shellQuote(value)])
            precondition(String(decoding: data, as: UTF8.self) == value, "Shell quoting changed data")
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".app")
        defer { try? FileManager.default.removeItem(at: temp) }
        let tool = temp.appendingPathComponent("Contents/Resources/createinstallmedia")
        try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        var rejected = false
        do { try verifyAppleInstaller(temp) } catch { rejected = true }
        precondition(rejected, "Unsigned createinstallmedia must be rejected")
        try FileManager.default.removeItem(at: tool)
        try FileManager.default.createSymbolicLink(at: tool, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        rejected = false
        do { try verifyAppleInstaller(temp) } catch { rejected = true }
        precondition(rejected, "An unrelated Apple-signed executable must not be accepted as createinstallmedia")
        let target = USBVolume(id: "disk999s2", name: "Test's USB", path: "/Volumes/Test's USB", uuid: "not-a-real-volume", size: 100, wholeDisk: "disk999", mediaName: "Fixture", diskSize: 2048, deviceTreePath: "fixture")
        let iso = VerifiedISO(url: URL(fileURLWithPath: "/tmp/fixture.iso"), checksum: String(repeating: "a", count: 64), size: 1024)
        let oversizedISO = VerifiedISO(url: iso.url, checksum: iso.checksum, size: 4096)
        do {
            _ = try isoMediaCommand(target, oversizedISO)
            fatalError("An ISO larger than the destination disk must be rejected")
        } catch {
            precondition((error as NSError).domain == "muCus" && (error as NSError).code == 10)
        }
        let rawISOCommand = try isoMediaCommand(target, iso)
        precondition(!rawISOCommand.contains(target.path), "Raw ISO imaging must not access the mounted USB volume")
        precondition(rawISOCommand.contains("/dev/disk999s2") && rawISOCommand.contains("/dev/disk999"), "Raw ISO imaging must validate the partition and write to the physical device")
        _ = try run("/bin/bash", ["-n", "-c", rawISOCommand])
        try verifyUSBMinimumCapacity(target, installer: temp)
        let image = temp.appendingPathComponent("Contents/SharedSupport/SharedSupport.dmg")
        try FileManager.default.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0, count: 101).write(to: image)
        do {
            try verifyUSBMinimumCapacity(target, installer: temp)
            fatalError("A payload larger than the destination must fail before authorization")
        } catch let error as USBTooSmall {
            precondition(error.target == target && error.payloadSize == 101)
        }
        try Data(repeating: 0, count: 99).write(to: image)
        try verifyUSBMinimumCapacity(target, installer: temp)
        let command = mediaCommand(target, temp)
        // Syntax-check the wrapper without executing it or any disk command.
        _ = try run("/bin/bash", ["-n", "-c", command])
        // Decode the outer bash argument as data; never execute the disk commands.
        let commandBody = try run("/bin/bash", ["-c", "printf '%s' " + String(command.dropFirst("/bin/bash -c ".count))])
        let commandText = String(decoding: commandBody, as: UTF8.self)
        let mountedPathUses = commandText.components(separatedBy: shellQuote(target.path)).count - 1
        precondition(mountedPathUses == 2, "The mount path is only compared for identity and passed to createinstallmedia")
        let diskQueries = commandText.components(separatedBy: "\n").filter { $0.contains("/usr/sbin/diskutil") }
        precondition(!diskQueries.isEmpty && diskQueries.allSatisfy { $0.contains("info -plist '/dev/disk") && !$0.contains(target.path) },
                     "Privileged identity queries must use device nodes without accessing the mounted volume")
        precondition(!command.contains("ls -A"), "Creation must not preflight the mounted volume through an additional process")
        for field in ["VolumeUUID", "DeviceIdentifier", "MountPoint", "ParentWholeDisk", "Internal", "WholeDisk", "WritableVolume", "VirtualOrPhysical", "BusProtocol", "DeviceTreePath", "MediaName", "TotalSize"] {
            precondition(command.contains(field), "Missing privileged disk identity check")
        }
        precondition(command.contains("com.apple.InstallAssistant.createinstallmedia") && command.contains("-R=") && command.contains("anchor apple") && command.contains("--nointeraction"))
        precondition(command.contains("/usr/bin/script -q /dev/null"))
        let tty = try run("/usr/bin/script", ["-q", "/dev/null", "/bin/sh", "-c", "test -t 1 && echo terminal-attached"])
        precondition(String(decoding: tty, as: UTF8.self).contains("terminal-attached"))
        do {
            _ = try run("/usr/bin/script", ["-q", "/dev/null", "/bin/sh", "-c", "exit 42"])
            fatalError("Terminal wrapper swallowed a failed exit")
        } catch { precondition((error as NSError).code == 42) }
        var failed = false
        do { _ = try run("/usr/bin/false", []) } catch { failed = true }
        precondition(failed, "Failed operations must not report success")
        print("PASS: catalog parsing/deduplication/path validation; shell injection round trips; unsigned installer rejection; command syntax; privileged identity checks; failure propagation. No disks written.")
    }
}
