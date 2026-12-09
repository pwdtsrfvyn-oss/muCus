import Foundation
import Dispatch

struct USBVolume: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let uuid: String
    let size: Int64
    let wholeDisk: String
    let mediaName: String
    let diskSize: Int64
    let deviceTreePath: String
}

// Foundation's waitUntilExit uses a thread run loop. Streaming callbacks may
// resume an async task on another thread, so observe termination independently.
private final class ProcessCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private let group = DispatchGroup()
    private var status: Int32 = -1
    init() { group.enter() }
    func finish(_ status: Int32) {
        lock.lock(); self.status = status; lock.unlock()
        group.leave()
    }
    func wait() -> Int32 {
        group.wait()
        lock.lock(); defer { lock.unlock() }
        return status
    }
}

func run(_ executable: String, _ args: [String], input: Data? = nil) throws -> Data {
    let p = Process(); let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: executable)
    p.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { _, new in new }
    // Keep diagnostics out of machine-readable stdout (diskutil emits plists).
    let errorURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    guard FileManager.default.createFile(atPath: errorURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
        throw NSError(domain: "muCus", code: 4, userInfo: [NSLocalizedDescriptionKey: "Cannot create command diagnostic buffer."])
    }
    let errorHandle = try FileHandle(forWritingTo: errorURL)
    defer { try? errorHandle.close(); try? FileManager.default.removeItem(at: errorURL) }
    let inputPipe = input.map { _ in Pipe() }
    p.standardInput = inputPipe as Any? ?? FileHandle.nullDevice
    p.arguments = args; p.standardOutput = pipe; p.standardError = errorHandle
    let completion = ProcessCompletion()
    p.terminationHandler = { completion.finish($0.terminationStatus) }
    try p.run()
    if let input, let inputPipe {
        try? inputPipe.fileHandleForWriting.write(contentsOf: input)
        try? inputPipe.fileHandleForWriting.close()
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let status = completion.wait()
    guard status == 0 else { throw NSError(domain: "muCus", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Command failed: \(executable)\n\(String(decoding: data + ((try? Data(contentsOf: errorURL)) ?? Data()), as: UTF8.self))"]) }
    return data
}
func plist(_ args: [String]) throws -> [String: Any] {
    let data = try run("/usr/sbin/diskutil", args)
    guard let dictionary = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
        throw NSError(domain: "muCus", code: 5, userInfo: [NSLocalizedDescriptionKey: "diskutil returned an unexpected property list."])
    }
    return dictionary
}
func usbVolumes() throws -> [USBVolume] {
    let listing = try plist(["list", "-plist", "external", "physical"])
    let disks = listing["AllDisksAndPartitions"] as? [[String: Any]] ?? []
    var result: [USBVolume] = []
    for disk in disks {
        guard let whole = disk["DeviceIdentifier"] as? String else { continue }
        guard let physical = try? plist(["info", "-plist", whole]) else { continue }
        guard physical["Internal"] as? Bool == false, physical["BusProtocol"] as? String == "USB", physical["WholeDisk"] as? Bool == true, physical["VirtualOrPhysical"] as? String == "Physical", let tree = physical["DeviceTreePath"] as? String, let mediaName = physical["MediaName"] as? String, let diskSize = (physical["TotalSize"] as? NSNumber)?.int64Value else { continue }
        for part in disk["Partitions"] as? [[String: Any]] ?? [] {
            guard let id = part["DeviceIdentifier"] as? String else { continue }
            guard let info = try? plist(["info", "-plist", id]) else { continue }
            guard info["WritableVolume"] as? Bool == true, let path = info["MountPoint"] as? String, path.hasPrefix("/Volumes/"), let uuid = info["VolumeUUID"] as? String, let name = info["VolumeName"] as? String else { continue }
            result.append(USBVolume(id: id, name: name, path: path, uuid: uuid, size: (info["TotalSize"] as? NSNumber)?.int64Value ?? 0, wholeDisk: whole, mediaName: mediaName, diskSize: diskSize, deviceTreePath: tree))
        }
    }
    return result
}
func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
func appleQuote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }


let appleMediaRequirement = "anchor apple and identifier \"com.apple.InstallAssistant.createinstallmedia\""

func verifyAppleInstaller(_ app: URL) throws {
    let tool = app.appendingPathComponent("Contents/Resources/createinstallmedia")
    guard app.pathExtension == "app", FileManager.default.isExecutableFile(atPath: tool.path) else {
        throw NSError(domain: "muCus", code: 2, userInfo: [NSLocalizedDescriptionKey: "Choose a full Install macOS application from Apple."])
    }
    _ = try run("/usr/bin/codesign", ["--verify", "--strict", "-R=" + appleMediaRequirement, tool.path])
}

struct USBTooSmall: LocalizedError {
    let target: USBVolume
    let payloadSize: Int64

    var errorDescription: String? {
        let capacity = ByteCountFormatter.string(fromByteCount: target.size, countStyle: .file)
        let payload = ByteCountFormatter.string(fromByteCount: payloadSize, countStyle: .file)
        return "\(target.mediaName) has a \(capacity) destination volume. The installer image alone is \(payload). Select a larger USB drive, such as a 32 GB drive."
    }
}

func verifyUSBMinimumCapacity(_ target: USBVolume, installer: URL) throws {
    let image = installer.appendingPathComponent("Contents/SharedSupport/SharedSupport.dmg")
    // Older installers may package their payload differently. Apple checks the
    // complete space requirement when it runs, including its own overhead.
    guard target.size > 0, let size = try? image.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          Int64(size) > target.size else { return }
    throw USBTooSmall(target: target, payloadSize: Int64(size))
}

// No interpolation is executed by a shell until every value has been shell-quoted.
// Recheck both partition and physical parent inside the privileged process.
func mediaCommand(_ target: USBVolume, _ app: URL) -> String {
    let tool = app.appendingPathComponent("Contents/Resources/createinstallmedia").path
    let partitionDevice = "/dev/" + target.id
    let checks: [(String, String, String)] = [
        // Validate the mounted volume by its device node. Repeated diskutil or
        // ls calls through /Volumes caused redundant macOS privacy prompts.
        (partitionDevice, "VolumeUUID", target.uuid),
        (partitionDevice, "DeviceIdentifier", target.id),
        (partitionDevice, "MountPoint", target.path),
        (partitionDevice, "ParentWholeDisk", target.wholeDisk),
        (partitionDevice, "Internal", "false"),
        (partitionDevice, "WritableVolume", "true"),
        ("/dev/" + target.wholeDisk, "Internal", "false"),
        ("/dev/" + target.wholeDisk, "WholeDisk", "true"),
        ("/dev/" + target.wholeDisk, "VirtualOrPhysical", "Physical"),
        ("/dev/" + target.wholeDisk, "BusProtocol", "USB"),
        ("/dev/" + target.wholeDisk, "DeviceTreePath", target.deviceTreePath),
        ("/dev/" + target.wholeDisk, "MediaName", target.mediaName),
        ("/dev/" + target.wholeDisk, "TotalSize", String(target.diskSize))
    ]
    var commands = ["set -euo pipefail", "export PATH=/usr/bin:/bin:/usr/sbin:/sbin", "/usr/bin/codesign --verify --strict " + shellQuote("-R=" + appleMediaRequirement) + " " + shellQuote(tool)]
    for (device, field, expected) in checks {
        commands.append("actual=$(/usr/sbin/diskutil info -plist " + shellQuote(device) + " | /usr/bin/plutil -extract " + shellQuote(field) + " raw -o - -)")
        commands.append("[ \"$actual\" = " + shellQuote(expected) + " ] || { echo 'Target identity changed; refusing to erase.' >&2; exit 42; }")
    }
    // Let createinstallmedia request the needed mounted-volume access once,
    // after the user has confirmed the target, instead of preflighting /Volumes.
    // Give Apple’s tool a terminal while the outer wrapper captures its output.
    commands.append("exec /usr/bin/script -q /dev/null " + shellQuote(tool) + " --volume " + shellQuote(target.path) + " --nointeraction 2>&1")
    return "/bin/bash -c " + shellQuote(commands.joined(separator: "\n"))
}

private func isoReadBack(_ rawDevice: String, size: Int64) -> String {
    // Read the exact image length using sector-aligned raw device requests.
    let blockSize: Int64 = 1_048_576
    let fullBlocks = size / blockSize
    let tailSectors = (size % blockSize) / 512
    var readBack = "/bin/dd if=" + shellQuote(rawDevice) + " bs=1m count=" + String(fullBlocks)
    if fullBlocks == 0 { readBack = ":" }
    if tailSectors > 0 {
        readBack += " && /bin/dd if=" + shellQuote(rawDevice) + " bs=512 skip=" +
            String(fullBlocks * (blockSize / 512)) + " count=" + String(tailSectors)
    }
    return readBack
}

func isoVerificationCommand(_ target: USBVolume, _ iso: VerifiedISO) -> String {
    let device = "/dev/" + target.wholeDisk
    let fields = [("Internal", "false"), ("BusProtocol", "USB"),
                  ("WholeDisk", "true"), ("VirtualOrPhysical", "Physical"),
                  ("TotalSize", String(target.diskSize)), ("DeviceTreePath", target.deviceTreePath),
                  ("MediaName", target.mediaName)]
    var commands = ["set -euo pipefail"]
    for (key, value) in fields {
        commands.append("actual=$(/usr/sbin/diskutil info -plist " + shellQuote(device) + " | /usr/bin/plutil -extract " + shellQuote(key) + " raw -o - -)")
        commands.append("[ \"$actual\" = " + shellQuote(value) + " ] || { echo 'USB identity changed.' >&2; exit 42; }")
    }
    let ranges = """
    function emit() { if (start == last) printf "%.0f\\n", start; else printf "%.0f–%.0f\\n", start,last }
    { sector=int(($1-1)/512); if (seen && sector==last) next
      if (!seen || sector!=last+1) { if (seen) emit(); start=sector }
      last=sector; seen=1; total++ }
    END { if (seen) emit(); printf "Differing sectors: %.0f\\n", total }
    """
    commands += [
        "echo 'Comparing USB with ISO. Sector numbers start at 0 (512 bytes each).'",
        "set +e",
        "{ " + isoReadBack("/dev/r" + target.wholeDisk, size: iso.size) + "; } | /usr/bin/cmp -l " + shellQuote(iso.url.path) + " - | /usr/bin/awk " + shellQuote(ranges),
        "statuses=(\"${PIPESTATUS[@]}\")",
        "[ \"${statuses[0]}\" = 0 ] && [ \"${statuses[1]}\" -le 1 ] && [ \"${statuses[2]}\" = 0 ] || { echo 'Comparison could not complete.' >&2; exit 45; }"
    ]
    return "/bin/bash -c " + shellQuote(commands.joined(separator: "\n"))
}

/// Build a privileged whole-device writer for a publisher-verified ISO. The
/// caller must still request explicit user confirmation before invoking it.
func isoMediaCommand(_ target: USBVolume, _ iso: VerifiedISO) throws -> String {
    guard target.wholeDisk.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil,
          target.id.range(of: #"^disk[0-9]+s[0-9]+$"#, options: .regularExpression) != nil,
          target.diskSize > 0, iso.size > 0, iso.size.isMultiple(of: 512),
          iso.size <= target.diskSize,
          iso.checksum.range(of: #"^[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil else {
        throw NSError(domain: "muCus", code: 10, userInfo: [NSLocalizedDescriptionKey: "The ISO size, checksum, or selected USB identity is invalid."])
    }
    let device = "/dev/" + target.wholeDisk
    let partitionDevice = "/dev/" + target.id
    let rawDevice = "/dev/r" + target.wholeDisk
    let checks: [(String, String, String)] = [
        (device, "Internal", "false"), (device, "WholeDisk", "true"),
        (device, "VirtualOrPhysical", "Physical"), (device, "BusProtocol", "USB"),
        (device, "DeviceTreePath", target.deviceTreePath), (device, "MediaName", target.mediaName),
        (device, "TotalSize", String(target.diskSize)),
        // Query the partition by its device node. Touching /Volumes here can
        // trigger removable-volume TCC prompts even though raw imaging needs
        // no filesystem access.
        (partitionDevice, "VolumeUUID", target.uuid),
        (partitionDevice, "ParentWholeDisk", target.wholeDisk)
    ]
    let readBack = isoReadBack(rawDevice, size: iso.size)
    var commands = ["set -euo pipefail", "export PATH=/usr/bin:/bin:/usr/sbin:/sbin"]
    for (disk, field, expected) in checks {
        commands.append("actual=$(/usr/sbin/diskutil info -plist " + shellQuote(disk) + " | /usr/bin/plutil -extract " + shellQuote(field) + " raw -o - -)")
        commands.append("[ \"$actual\" = " + shellQuote(expected) + " ] || { echo 'USB identity changed; refusing to erase.' >&2; exit 42; }")
    }
    commands += [
        "echo " + shellQuote("Target USB: \(target.mediaName) · \(target.diskSize) bytes (/dev/\(target.wholeDisk))"),
        "echo " + shellQuote("Source ISO: \(iso.url.lastPathComponent) · \(iso.size) bytes"),
        "actual=$(/usr/bin/shasum -a 256 " + shellQuote(iso.url.path) + " | /usr/bin/awk '{print $1}')",
        "[ \"$actual\" = " + shellQuote(iso.checksum) + " ] || { echo 'ISO checksum changed; refusing to write.' >&2; exit 43; }",
        "echo 'Unmounting the selected USB drive…'",
        "/usr/sbin/diskutil unmountDisk " + shellQuote(device),
        // Keep the write handle open through verification so macOS cannot
        // probe and mount the newly written filesystem on writer close.
        "exec 3<> " + shellQuote(rawDevice),
        "echo 'Writing ISO to USB…'",
        // SIGINFO makes BSD dd report its real byte count periodically.
        "/bin/dd if=" + shellQuote(iso.url.path) + " bs=1m >&3 2>&2 &",
        "writer=$!",
        "while /bin/kill -0 \"$writer\" 2>/dev/null; do /bin/sleep 1; /bin/kill -INFO \"$writer\" 2>/dev/null || true; done",
        "wait \"$writer\"",
        "/bin/sync",
        "echo 'Verifying USB contents…'",
        "actual=$({ " + readBack + "; } | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')",
        "if [ \"$actual\" != " + shellQuote(iso.checksum) + " ]; then",
        "  echo 'USB read-back verification failed; the written bytes do not match the verified ISO.' >&2",
        "  echo " + shellQuote("Expected SHA-256: \(iso.checksum)") + " >&2",
        "  echo \"Read-back SHA-256: $actual\" >&2",
        "  echo 'The USB is not verified. Reconnect and retry; if this repeats, try another drive.' >&2",
        "  exit 44",
        "fi",
        "echo 'USB installer is ready. Eject the drive before unplugging.'"
    ]
    return "/bin/bash -c " + shellQuote(commands.joined(separator: "\n"))
}

struct MacOSInstaller: Identifiable, Hashable {
    let title: String
    let version: String
    let build: String
    var catalogSizeKiB: Int64? = nil

    var recommendedUSBLabel: String {
        guard let size = catalogSizeKiB, size > 0 else { return "(32 GB USB suggested; size unavailable)" }
        // Use at most 80% of the advertised capacity for the catalog payload.
        // The rest allows for formatted capacity and Apple’s boot files.
        let gigabytes = Double(size) * 1024 / 1_000_000_000
        if let tier = [16, 32, 64, 128, 256, 512, 1024].first(where: { gigabytes <= Double($0) * 0.8 }) {
            return "(\(tier) GB USB recommended)"
        }
        return "(USB size varies; check capacity)"
    }

    var id: String { version + "-" + build }
    var label: String { title + " " + version + (build.isEmpty ? "" : " (" + build + ")") }
    var applicationURL: URL {
        URL(fileURLWithPath: "/Applications").appendingPathComponent("Install " + title + ".app")
    }
}

func parseInstallerCatalog(_ output: String) -> [MacOSInstaller] {
    // softwareupdate supplies the live, host-compatible catalog; no baked-in versions.
    let pattern = #"Title:\s*(.+?),\s*Version:\s*([0-9]+(?:\.[0-9]+){1,2}),.*?Build:\s*([^,\s]+)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let sizeRegex = try? NSRegularExpression(pattern: #"Size:\s*([0-9]+)\s*KiB\b"#)
    var seen = Set<String>()
    return output.components(separatedBy: .newlines).compactMap { line in
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let titleRange = Range(match.range(at: 1), in: line),
              let versionRange = Range(match.range(at: 2), in: line),
              let buildRange = Range(match.range(at: 3), in: line) else { return nil }
        let title = String(line[titleRange]).trimmingCharacters(in: .whitespaces)
        guard title.hasPrefix("macOS "), !title.contains("/"), !title.contains("..") else { return nil }
        let sizeRange = sizeRegex?.firstMatch(in: line, range: range).flatMap { Range($0.range(at: 1), in: line) }
        let size = sizeRange.flatMap { Int64(line[$0]) }
        let item = MacOSInstaller(title: title, version: String(line[versionRange]),
                                  build: String(line[buildRange]), catalogSizeKiB: size)
        guard seen.insert(item.id).inserted else { return nil }
        return item
    }
}

func liveInstallerCatalog() throws -> [MacOSInstaller] {
    let output = try run("/usr/sbin/softwareupdate", ["--list-full-installers"])
    let installers = parseInstallerCatalog(String(decoding: output, as: UTF8.self))
    guard !installers.isEmpty else {
        throw NSError(domain: "muCus", code: 3, userInfo: [NSLocalizedDescriptionKey: "Apple returned no available full installers for this Mac. Check your connection and refresh, or choose an existing installer."])
    }
    return installers
}

// Called from the detached download task, keeping blocking pipe reads off the UI.
func runStreaming(_ executable: String, _ args: [String], onOutput: (String) async -> Void) async throws -> Data {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { _, new in new }
    process.standardOutput = pipe
    process.standardError = pipe
    process.standardInput = FileHandle.nullDevice
    let completion = ProcessCompletion()
    process.terminationHandler = { completion.finish($0.terminationStatus) }
    try process.run()
    var output = Data()
    while true {
        let chunk = pipe.fileHandleForReading.availableData
        if chunk.isEmpty { break }
        output.append(chunk)
        // Bound memory and SwiftUI re-render work during verbose or long downloads.
        if output.count > 1_048_576 { output = Data(output.suffix(1_048_576)) }
        await onOutput(String(decoding: output, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
    }
    let status = completion.wait()
    guard status == 0 else {
        throw NSError(domain: "muCus", code: Int(status), userInfo: [NSLocalizedDescriptionKey: String(decoding: output, as: UTF8.self)])
    }
    return output
}

private actor LoggedCommandResult {
    var result: Result<Data, Error>?
    func finish(_ result: Result<Data, Error>) { self.result = result }
}

// Authorization Services does not stream do-shell-script stdout. The elevated
// shell creates its own log exclusively inside a private user-owned directory.
// noclobber prevents redirecting root output through a pre-existing symlink.
let diagnosticLogURLKey = "MuCusDiagnosticLogURL"

func runWithLiveLog(_ command: String,
                    diagnosticDirectory: URL? = nil,
                    execute: @escaping (String) throws -> Data,
                    onOutput: (String) async -> Void) async throws -> String {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("muCus-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: directory) }
    let logURL = directory.appendingPathComponent("progress.log")
    let readyURL = directory.appendingPathComponent("reader-ready")
    // Never start a destructive command until the GUI has opened the root log.
    let script = "set -euo pipefail\numask 022\nset -C\nexec > " + shellQuote(logURL.path) + " 2>&1\nprintf 'Administrator authorization granted. Waiting for progress reader…\\n'\n" +
        "for ((attempt=0; attempt<150; attempt++)); do\n  if [[ -f " + shellQuote(readyURL.path) + " ]]; then exec " + command + "; fi\n  /bin/sleep 0.1\ndone\necho 'Progress reader unavailable. Refusing to start the operation.' >&2\nexit 74"
    let wrapped = "/bin/bash -c " + shellQuote(script)
    let completion = LoggedCommandResult()
    Task.detached {
        let result = Result { try execute(wrapped) }
        await completion.finish(result)
    }
    var reader: FileHandle?
    defer { try? reader?.close() }
    var output = Data()
    var readerError: String?
    while true {
        let finished = await completion.result
        if reader == nil, FileManager.default.fileExists(atPath: logURL.path) {
            do {
                reader = try FileHandle(forReadingFrom: logURL)
                try Data().write(to: readyURL, options: .withoutOverwriting)
            } catch { readerError = error.localizedDescription }
        }
        var changed = false
        if let reader {
            do {
                while let chunk = try reader.read(upToCount: 65_536), !chunk.isEmpty {
                    output.append(chunk)
                    if output.count > 1_048_576 { output = Data(output.suffix(1_048_576)) }
                    changed = true
                }
            } catch { readerError = error.localizedDescription }
        }
        if changed {
            await onOutput(String(decoding: output, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        }
        if let finished {
            let text = String(decoding: output, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            var failure: Error?
            do { _ = try finished.get() } catch { failure = error }
            var diagnostic = text
            if let readerError { diagnostic += "\nProgress capture error: " + readerError }
            if let failure { diagnostic += "\n" + failure.localizedDescription }
            let base = diagnosticDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/muCus")
            var savedLog: URL?
            do {
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let saved = base.appendingPathComponent("operation-" + UUID().uuidString + ".log")
                // This copy is created by the GUI user, never by the elevated shell.
                guard FileManager.default.createFile(atPath: saved.path, contents: Data(diagnostic.utf8), attributes: [.posixPermissions: 0o600]) else {
                    throw NSError(domain: "muCus", code: 7)
                }
                savedLog = saved
            } catch { diagnostic += "\nCould not save the diagnostic log: " + error.localizedDescription }
            if failure != nil {
                if let savedLog { diagnostic += "\nDiagnostic log saved: " + savedLog.path }
                var info: [String: Any] = [NSLocalizedDescriptionKey: diagnostic]
                if let savedLog { info[diagnosticLogURLKey] = savedLog }
                throw NSError(domain: "muCus", code: 6, userInfo: info)
            }
            return text + (readerError.map { "\nProgress capture warning: " + $0 } ?? "")
        }
        // Do not abandon a privileged writer if the UI task is cancelled.
        await Task.detached { try? await Task.sleep(nanoseconds: 100_000_000) }.value
    }
}

func verifyUserVolumeAccess(_ target: USBVolume) throws {
    do { _ = try FileManager.default.contentsOfDirectory(atPath: target.path) }
    catch {
        throw NSError(domain: "muCus", code: 8, userInfo: [NSLocalizedDescriptionKey: "macOS could not access the selected USB volume. Allow muCus access to removable volumes in System Settings → Privacy & Security → Files and Folders, then try again.\n" + error.localizedDescription])
    }
}

func volumeAccessCommand(_ target: USBVolume) -> String {
    "/bin/ls -A " + shellQuote(target.path) + " >/dev/null || { echo 'macOS denied access to the selected USB volume. Check muCus removable-volume permission before erasing.' >&2; exit 77; }"
}

struct ImagingProgress {
    let startedAt = Date()
    private(set) var percent = 0
    private(set) var stage = "Validating USB access"
    private var readings: [(time: Date, percent: Int)] = []
    private var copying = false
    private var estimateAnchor: (time: Date, value: Double)?
    private let startupSeconds: Double = 300
    private let defaultCopySeconds: Double = 1_200

    mutating func update(_ output: String, at time: Date = Date()) {
        let phases: [(marker: String, label: String, base: Int, span: Int)] = [
            ("Erasing disk:", "Erasing USB", 2, 8),
            ("Copying essential files", "Copying essential files", 11, 0),
            ("Copying the macOS RecoveryOS", "Copying RecoveryOS", 12, 0),
            ("Making disk bootable", "Making USB bootable", 14, 0),
            ("Copying to disk:", "Copying installer", 16, 82),
            ("Install media now available", "Finishing", 99, 0),
            ("Install media is now available", "Finishing", 99, 0)
        ]
        let matches = phases.compactMap { phase in
            output.range(of: phase.marker, options: [.backwards, .caseInsensitive]).map { (phase, $0) }
        }
        guard let (phase, range) = matches.max(by: { $0.1.lowerBound < $1.1.lowerBound }) else { return }
        let line = output[range.upperBound...].prefix { !$0.isNewline }
        let reported = line.split(whereSeparator: { !$0.isNumber && $0 != "%" })
            .compactMap { token in token.last == "%" ? Int(token.dropLast()) : nil }
            .filter { (0...100).contains($0) }.last
        let previousEstimate = estimatedPercent(at: time)
        stage = phase.label
        copying = phase.marker == "Copying to disk:" && (reported ?? 0) < 100
        percent = max(percent, phase.base + phase.span * (reported ?? 0) / 100)
        if (phase.marker == "Erasing disk:" || phase.marker == "Copying to disk:"), reported == 100 {
            stage = phase.marker == "Erasing disk:" ? "Preparing installer files" : "Finishing"
        }
        if copying, let reported, reported > (readings.last?.percent ?? -1) {
            readings.append((time, reported))
            readings = Array(readings.suffix(3))
        }
        estimateAnchor = (time, previousEstimate)
    }

    func activity(at now: Date) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(startedAt)))
        let duration = String(format: "%d:%02d", elapsed / 60, elapsed % 60)
        return "\(duration) elapsed"
    }

    private var secondsPerCopyPercent: Double {
        if let first = readings.first, let last = readings.last, last.percent > first.percent {
            let elapsed = last.time.timeIntervalSince(first.time)
            if elapsed >= 15 { return elapsed / Double(last.percent - first.percent) }
        }
        return defaultCopySeconds / 100
    }

    func estimatedPercent(at now: Date) -> Double {
        let base = estimateAnchor?.value ?? 0
        let sinceAnchor = max(0, now.timeIntervalSince(estimateAnchor?.time ?? startedAt))
        let observed = Double(percent)
        let catchUp = max(0, observed - base) * min(1, sinceAnchor / 8)
        let speed = copying ? 0.82 / secondsPerCopyPercent : 16 / startupSeconds
        return min(99.5, base + catchUp + sinceAnchor * speed)
    }

    func displayEstimate(at now: Date) -> Double? {
        let estimate = estimatedPercent(at: now)
        guard eta(at: now) != nil, estimate < 95 || percent >= 95 else { return nil }
        return estimate
    }

    func eta(at now: Date) -> String? {
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        let seconds: Double
        if let last = readings.last {
            seconds = Double(100 - last.percent) * secondsPerCopyPercent
                - max(0, now.timeIntervalSince(last.time)) + 5
        } else {
            seconds = max(0, startupSeconds - elapsed) + defaultCopySeconds
        }
        if seconds <= 0 { return nil }
        if seconds < 60 { return "About 1 min or less" }
        return "About \(Int((seconds / 60).rounded())) min left"
    }
}
