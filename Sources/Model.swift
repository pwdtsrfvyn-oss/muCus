import SwiftUI
import AppKit
import Foundation

@MainActor enum OperationState {
    static var busy = false
}

@MainActor final class Model: ObservableObject {
    private let services: Services
    init(services: Services = .live) { self.services = services }

    enum ImagingResult { case running, ready, failed }
    @Published var imagingResult: ImagingResult?
    @Published var imagingFailureMessage: String?
    @Published var imagingTarget: USBVolume?
    @Published var imaging = ImagingProgress()
    @Published var changingInstaller = false
    @Published var showDetails = false

    @Published var volumes: [USBVolume] = []
    @Published var selected: USBVolume?
    @Published var installer: URL?
    @Published var busy = false { didSet { OperationState.busy = busy } }
    @Published var log = "Select a full macOS installer and a USB volume."
    @Published var diagnosticLogURL: URL?
    @Published var confirm = false
    @Published var pendingTarget: USBVolume?
    @Published var pendingInstaller: URL?
    @Published var pendingISO: VerifiedISO?
    @Published var availableInstallers: [MacOSInstaller] = []
    @Published var selectedMacOS: MacOSInstaller?
    @Published var listingInstallers = false
    @Published var busyMessage = "Creating installer…"

    func loadAvailableInstallers() {
        guard !listingInstallers, !busy else { return }
        listingInstallers = true
        availableInstallers = []
        selectedMacOS = nil
        log = "Checking Apple’s live catalog of available full macOS installers…"
        Task.detached {
            do {
                let catalog = try self.services.catalog()
                await MainActor.run {
                    self.availableInstallers = catalog
                    self.listingInstallers = false
                    if !self.busy { self.log = "Apple offers \(catalog.count) full installers for this Mac. Select a version to download, or choose an existing installer." }
                }
            } catch {
                await MainActor.run {
                    self.listingInstallers = false
                    if !self.busy { self.log = "Unable to load Apple’s installer list: \(error.localizedDescription)" }
                }
            }
        }
    }

    @Published private(set) var installerFetchStarted: Date?
    @Published private(set) var fetchedInstallerReady = false

    func installerFetchProgress(at now: Date) -> Double {
        if fetchedInstallerReady { return 1 }
        guard let started = installerFetchStarted else { return 0 }
        let elapsed = max(0, now.timeIntervalSince(started))
        // Approach completion gradually even if Apple takes longer than expected.
        // Only successful verification can fill the bar.
        return min(0.99, 0.99 * (1 - exp(-elapsed / 600)))
    }

    @Published private(set) var localInstallers: [URL] = []
    private var discoveringInstallers = false

    func discoverInstallers() {
        guard !discoveringInstallers else { return }
        discoveringInstallers = true
        let verify = services.verify
        Task.detached {
            let folder = URL(fileURLWithPath: "/Applications", isDirectory: true)
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            let installers = entries.filter { url in
                guard url.pathExtension == "app", url.lastPathComponent.hasPrefix("Install macOS"),
                      FileManager.default.fileExists(atPath: url.appendingPathComponent(
                        "Contents/SharedSupport/SharedSupport.dmg").path) else { return false }
                return (try? verify(url)) != nil
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            await MainActor.run {
                self.localInstallers = installers
                self.discoveringInstallers = false
            }
        }
    }

    @Published private(set) var ubuntuISO: VerifiedISO?
    @Published private(set) var ubuntuBytes: (received: Int64, total: Int64)?
    @Published private(set) var imagingISO = false

    func downloadLinux(_ selection: LinuxInstaller) {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose where to save the verified installer ISO."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        fetchedInstallerReady = false
        installerFetchStarted = nil
        ubuntuISO = nil
        installer = nil
        ubuntuBytes = nil
        showDetails = false
        busy = true
        busyMessage = "Preparing Linux installer download…"
        log = busyMessage
        Task.detached {
            do {
                let iso = try await LinuxDownload.fetch(selection, to: folder, status: { message in
                    await MainActor.run {
                        self.busyMessage = message
                        self.ubuntuBytes = nil
                        self.log = message
                    }
                }, progress: { received, total in
                    Task { @MainActor in
                        guard self.busy, self.busyMessage.hasPrefix("Downloading") else { return }
                        if received >= (self.ubuntuBytes?.received ?? 0) { self.ubuntuBytes = (received, total) }
                    }
                })
                await MainActor.run {
                    self.ubuntuISO = iso
                    self.log = "Installer ready. ISO checksum verified: \(iso.checksum)"
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.log = "Linux installer download failed: \(error.localizedDescription)"
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    func changeLinuxISO() { ubuntuISO = nil; changingInstaller = true }

    func downloadInstaller() {
        guard !busy, let selection = selectedMacOS else { return }
        busy = true
        ubuntuISO = nil
        installer = nil
        showDetails = false
        fetchedInstallerReady = false
        installerFetchStarted = Date()
        busyMessage = "Downloading and preparing macOS \(selection.version)…"
        log = "Downloading \(selection.label) directly from Apple. This can take a long time and needs several gigabytes of free space. Download progress appears below as Apple reports it. No USB drive will be erased during download."
        Task.detached {
            do {
                let (downloadedURL, output) = try await self.services.download(selection) { progress in
                    await MainActor.run {
                        self.log = progress
                    }
                }
                await MainActor.run { self.busyMessage = "Verifying the macOS installer…" }
                try self.services.verify(downloadedURL)
                await MainActor.run {
                    let installerPath = downloadedURL.resolvingSymlinksInPath().path
                    for app in NSWorkspace.shared.runningApplications
                    where app.bundleURL?.resolvingSymlinksInPath().path == installerPath {
                        _ = app.hide()
                    }
                    self.installer = downloadedURL
                    self.fetchedInstallerReady = true
                    self.log = output + "\nInstaller ready. Select the USB destination to continue."
                    self.busy = false
                    self.refresh()
                    self.discoverInstallers()
                }
            } catch {
                await MainActor.run {
                    let action = self.busyMessage.hasPrefix("Verifying")
                        ? "Installer verification failed"
                        : "Download did not complete"
                    self.log = "\(action): \(error.localizedDescription)"
                    self.installerFetchStarted = nil
                    self.busy = false
                }
            }
        }
    }

    @Published var scanningUSB = false
    @Published var usbStatus = "USB scan not started."
    func refresh() {
        guard !scanningUSB, !busy else { return }
        scanningUSB = true
        usbStatus = "Scanning external USB volumes…"
        Task.detached {
            do {
                let discovered = try self.services.volumes()
                await MainActor.run {
                    self.volumes = discovered
                    if let selected = self.selected, !discovered.contains(selected) { self.selected = nil }
                    self.usbStatus = discovered.isEmpty
                        ? "No writable mounted USB volumes found. Connect a drive, or mount/prepare it in Disk Utility, then refresh."
                        : "Found \(discovered.count) writable USB volume(s)."
                    self.scanningUSB = false
                }
            } catch {
                await MainActor.run {
                    self.volumes = []; self.selected = nil
                    self.usbStatus = "USB scan failed: \(error.localizedDescription)"
                    self.scanningUSB = false
                }
            }
        }
    }
    func choose() {
        guard !busy else { return }
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications"); panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { chooseInstaller(url) }
    }

    func chooseInstaller(_ url: URL) {
        guard !busy else { return }
        changingInstaller = false
        ubuntuISO = nil
        fetchedInstallerReady = false
        installerFetchStarted = nil
        busy = true
        busyMessage = "Verifying Apple installer…"
        Task.detached {
            do {
                try self.services.verify(url)
                await MainActor.run {
                    self.installer = url
                    self.log = "Apple installer signature verified."
                    self.busy = false
                }
            } catch {
                await MainActor.run {
                    self.installer = nil
                    self.log = "Installer validation failed: \(error.localizedDescription)"
                    self.busy = false
                }
            }
        }
    }
    func checkAccess() {
        guard !busy, !scanningUSB, let target = selected else { return }
        busy = true
        diagnosticLogURL = nil
        busyMessage = "Checking USB access…"
        log = "Checking read access only. No files will be erased or changed. macOS may request administrator authorization."
        Task.detached {
            do {
                let result = try await self.services.checkAccess(target) { progress in
                    await MainActor.run { self.log = progress }
                }
                await MainActor.run { self.log = result; self.busy = false }
            } catch {
                await MainActor.run {
                    self.log = "USB access check failed: " + error.localizedDescription
                    self.diagnosticLogURL = (error as NSError).userInfo[diagnosticLogURLKey] as? URL
                    self.busy = false
                }
            }
        }
    }
    func start(_ target: USBVolume, _ app: URL, confirmed: Bool) {
        guard !busy, !scanningUSB, selected == target, installer == app, confirmed else { return }; diagnosticLogURL = nil; busy = true; busyMessage = "Creating installer…"; log = "Waiting for administrator authorization. Do not unplug the USB drive."
        imagingFailureMessage = nil
        imagingTarget = target
        imagingISO = false
        imaging = ImagingProgress()
        imagingResult = .running
        Task.detached {
            do {
                let output = try await self.services.create(target, app) { progress in
                    await MainActor.run {
                        self.imaging.update(progress)
                        self.log = "Target: " + target.name + " (/dev/" + target.id + ")\n\n" + progress
                    }
                }
                await MainActor.run { self.log = output + "\nCompleted successfully."; self.imagingResult = .ready; self.busy = false; self.refresh() }
            } catch { await MainActor.run { self.imagingFailureMessage = (error as? USBTooSmall)?.errorDescription; self.imagingResult = .failed; self.log = "USB creation did not complete: \(error.localizedDescription)"; self.diagnosticLogURL = (error as NSError).userInfo[diagnosticLogURLKey] as? URL; self.busy = false; self.refresh() } }
        }
    }

    @Published var verificationReport: String?

    func verifySelectedUSB() {
        guard !busy, !scanningUSB, let target = selected, let iso = ubuntuISO else { return }
        busy = true
        busyMessage = "Verifying USB…"
        log = busyMessage
        Task.detached {
            let report: String
            do {
                report = try await verifyISOOnUSB(target, iso) { output in
                    await MainActor.run { self.log = output }
                }
            } catch {
                report = error.localizedDescription
            }
            await MainActor.run {
                self.log = report
                self.verificationReport = report
                self.busy = false
            }
        }
    }

    func startISO(_ target: USBVolume, _ iso: VerifiedISO, confirmed: Bool) {
        guard !busy, !scanningUSB, selected == target, ubuntuISO == iso, confirmed else { return }
        diagnosticLogURL = nil
        busy = true
        busyMessage = "Writing installer ISO to USB…"
        log = "Waiting for administrator authorization. This erases the entire physical USB drive."
        imagingFailureMessage = nil
        imagingTarget = target
        imagingISO = true
        ubuntuBytes = nil
        imaging = ImagingProgress()
        imagingResult = .running
        Task.detached {
            do {
                let output = try await self.services.writeISO(target, iso) { progress in
                    await MainActor.run {
                        self.log = progress
                        if progress.contains("Verifying USB contents") {
                            self.busyMessage = "Verifying USB contents…"
                        } else if let bytes = Self.lastTransferredBytes(in: progress) {
                            self.ubuntuBytes = (bytes, iso.size)
                        }
                    }
                }
                await MainActor.run {
                    self.log = output
                    self.imagingResult = .ready
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.imagingFailureMessage = "The USB could not be verified. Reconnect the drive and retry; if verification fails again, use a different USB drive."
                    self.imagingResult = .failed
                    self.log = "USB creation did not complete: \(error.localizedDescription)"
                    self.diagnosticLogURL = (error as NSError).userInfo[diagnosticLogURLKey] as? URL
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    private static func lastTransferredBytes(in output: String) -> Int64? {
        guard let regex = try? NSRegularExpression(pattern: #"(?m)^([0-9]+) bytes transferred"#) else { return nil }
        let ns = output as NSString
        guard let match = regex.matches(in: output, range: NSRange(location: 0, length: ns.length)).last,
              let value = Int64(ns.substring(with: match.range(at: 1))) else { return nil }
        return value
    }
}
