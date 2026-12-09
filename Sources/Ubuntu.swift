import Foundation

enum UbuntuArchitecture: String {
    case amd64, arm64
}

struct UbuntuRelease {
    let version: String
    let architecture: UbuntuArchitecture

    var filename: String { "ubuntu-\(version)-desktop-\(architecture.rawValue).iso" }

    var directory: URL {
        switch architecture {
        case .amd64: return URL(string: "https://releases.ubuntu.com/\(version)/")!
        case .arm64:
            let series = version.split(separator: ".").prefix(2).joined(separator: ".")
            return URL(string: "https://cdimage.ubuntu.com/ubuntu/releases/\(series)/release/")!
        }
    }

    static func latestVersion(in html: String) throws -> String {
        let pattern = #"(?i)<h2\b[^>]*>\s*Ubuntu\s+([0-9]{2}\.[0-9]{2}(?:\.[0-9]+)*)\s+LTS\b"#
        let regex = try NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            throw UbuntuDownloadError("Canonical’s latest Ubuntu Desktop LTS could not be identified.")
        }
        return String(html[range])
    }

    func checksum(in manifest: String) throws -> String {
        let matches = manifest.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let fields = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard fields.count == 2, fields[1] == "*" + filename || fields[1] == filename else { return nil }
            let hash = String(fields[0]).lowercased()
            return hash.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) == nil ? nil : hash
        }
        guard matches.count == 1 else {
            throw UbuntuDownloadError("The signed checksum list has no unique entry for \(filename).")
        }
        return matches[0]
    }
}

struct UbuntuDownloadError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private final class UbuntuTransferProgress: NSObject, URLSessionDownloadDelegate {
    let report: (Int64, Int64) -> Void
    init(report: @escaping (Int64, Int64) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        report(totalBytesWritten, totalBytesExpectedToWrite)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}

enum LinuxInstaller {
    case ubuntu(UbuntuArchitecture)
    case proxmox
}

struct VerifiedISO: Equatable {
    let url: URL
    let checksum: String
    let size: Int64
}

enum LinuxDownload {
    private static let fingerprint = "843938DF228D22F7B3742BC0D94AA3F0EFE21092"
    private static let trustedHosts = ["ubuntu.com", "releases.ubuntu.com", "cdimage.ubuntu.com", "keyserver.ubuntu.com", "download.proxmox.com", "enterprise.proxmox.com"]

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let url = http.url, url.scheme == "https",
              let host = url.host, trustedHosts.contains(host) else {
            throw UbuntuDownloadError("Canonical’s server returned an unexpected response.")
        }
    }

    private static func smallFile(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        try validate(response)
        guard data.count <= 4_000_000 else { throw UbuntuDownloadError("Ubuntu metadata is unexpectedly large.") }
        return data
    }

    static func fetch(_ selection: LinuxInstaller, to folder: URL,
                      status: @escaping (String) async -> Void,
                      progress: @escaping (Int64, Int64) -> Void) async throws -> VerifiedISO {
        switch selection {
        case .ubuntu(let architecture):
            return try await fetchUbuntu(architecture, to: folder, status: status, progress: progress)
        case .proxmox:
            let url = URL(string: "https://enterprise.proxmox.com/iso/proxmox-ve_9.3-1.iso")!
            let checksum = "cc4fc97b9ac3a5712ad5b665195753571923a18e11f5c2ebb113fdc29a50bd36"
            return try await transfer(url, expected: checksum, name: "Proxmox VE 9.3-1",
                                      to: folder, status: status, progress: progress)
        }
    }

    private static func fetchUbuntu(_ architecture: UbuntuArchitecture, to folder: URL,
                                    status: @escaping (String) async -> Void,
                                    progress: @escaping (Int64, Int64) -> Void) async throws -> VerifiedISO {
        guard let gpg = ["/opt/homebrew/bin/gpg", "/usr/local/bin/gpg", "/opt/local/bin/gpg"]
            .first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw UbuntuDownloadError("Install GnuPG to verify Ubuntu’s signature, then try again.")
        }
        let page = try await smallFile(URL(string: "https://ubuntu.com/download/desktop")!)
        let release = UbuntuRelease(version: try UbuntuRelease.latestVersion(in: String(decoding: page, as: UTF8.self)),
                                    architecture: architecture)
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("muCus-Ubuntu-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }
        await status("Verifying Ubuntu’s signed checksum list…")
        let manifest = staging.appendingPathComponent("SHA256SUMS")
        let signature = staging.appendingPathComponent("SHA256SUMS.gpg")
        let key = staging.appendingPathComponent("ubuntu.asc")
        try await smallFile(release.directory.appendingPathComponent("SHA256SUMS")).write(to: manifest)
        try await smallFile(release.directory.appendingPathComponent("SHA256SUMS.gpg")).write(to: signature)
        try await smallFile(URL(string: "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x" + fingerprint)!).write(to: key)
        let args = ["--no-options", "--batch", "--homedir", staging.path, "--no-auto-key-retrieve"]
        _ = try run(gpg, args + ["--import", key.path])
        let verdict = try run(gpg, args + ["--status-fd", "1", "--verify", signature.path, manifest.path])
        let signedByUbuntu = String(decoding: verdict, as: UTF8.self).split(whereSeparator: \.isNewline).contains { line in
            let fields = line.split(separator: " ")
            return fields.count >= 3 && fields[0] == "[GNUPG:]" && fields[1] == "VALIDSIG"
                && (fields[2] == fingerprint || (fields.count >= 12 && fields[fields.count - 1] == fingerprint))
        }
        guard signedByUbuntu else { throw UbuntuDownloadError("The checksum list was not signed by Ubuntu’s trusted CD image key.") }
        let expected = try release.checksum(in: String(contentsOf: manifest, encoding: .utf8))
        return try await transfer(release.directory.appendingPathComponent(release.filename),
                                  expected: expected, name: "Ubuntu \(release.version) LTS",
                                  to: folder, status: status, progress: progress)
    }

    private static func transfer(_ source: URL, expected: String, name: String, to folder: URL,
                                 status: (String) async -> Void,
                                 progress: @escaping (Int64, Int64) -> Void) async throws -> VerifiedISO {
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            await status("Verifying the existing ISO…")
            let size = try verify(destination, expected: expected)
            return VerifiedISO(url: destination, checksum: expected, size: size)
        }
        await status("Downloading \(name)…")
        let delegate = UbuntuTransferProgress(report: progress)
        let (temporary, response) = try await URLSession.shared.download(from: source, delegate: delegate)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try validate(response)
        await status("Verifying the ISO…")
        let size = try verify(temporary, expected: expected)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return VerifiedISO(url: destination, checksum: expected, size: size)
    }

    static func verify(_ url: URL, expected: String) throws -> Int64 {
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard metadata.isRegularFile == true, let size = metadata.fileSize, size > 0,
              size.isMultiple(of: 512) else { throw UbuntuDownloadError("The ISO is not a regular disk image with a valid size.") }
        let output = try run("/usr/bin/shasum", ["-a", "256", url.path])
        guard let actual = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isWhitespace).first, actual == expected else {
            throw UbuntuDownloadError("The ISO does not match the publisher’s SHA-256 checksum.")
        }
        return Int64(size)
    }
}
