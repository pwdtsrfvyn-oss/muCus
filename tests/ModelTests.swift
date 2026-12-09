import Foundation

final class Counter {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

actor DownloadGate {
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        if released { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func open() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@main struct ModelTests {
    @MainActor static func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition() {
            guard Date() < deadline else { throw NSError(domain: "Test timeout", code: 1) }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @MainActor static func main() async throws {
        let volume = USBVolume(id: "disk999s2", name: "Fixture", path: "/Volumes/Fixture", uuid: "fixture", size: 100, wholeDisk: "disk999", mediaName: "Test USB", diskSize: 200, deviceTreePath: "fixture")
        let release = MacOSInstaller(title: "macOS Fixture", version: "13.0", build: "TEST")
        let app = URL(fileURLWithPath: "/Applications/Install macOS Fixture.app")
        let failure = NSError(domain: "Fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Expected failure"])
        let gate = DownloadGate()
        let preparingGate = DownloadGate()
        let verificationGate = DispatchSemaphore(value: 0)
        let creationGate = DownloadGate()
        let writes = Counter()
        let scans = Counter()
        var services = Services(
            catalog: { [release] in [release] },
            volumes: { scans.increment(); Thread.sleep(forTimeInterval: 0.05); return [volume] },
            verify: { _ in verificationGate.wait() },
            download: { _, progress in
                await progress("Downloading: 25%")
                await gate.wait()
                await progress("Downloading: 25%\nInstalling: 90.0%")
                await preparingGate.wait()
                return (app, "Downloaded")
            },
            create: { _, _, progress in
                writes.increment()
                await progress("Copying to disk: 25%")
                await creationGate.wait()
                return "Created"
            }
        )
        services.checkAccess = { _, progress in
            await progress("Checking access only")
            return "Access passed; no files changed"
        }
        let model = Model(services: services)
        model.refresh(); model.refresh()
        precondition(model.scanningUSB, "Scan must return immediately without blocking main actor")
        try await waitUntil { !model.scanningUSB }
        precondition(scans.value == 1 && model.volumes == [volume])
        model.loadAvailableInstallers()
        try await waitUntil { !model.listingInstallers }
        precondition(model.availableInstallers == [release])
        model.selectedMacOS = release
        model.downloadInstaller()
        precondition(model.busy && OperationState.busy && model.installer == nil)
        try await waitUntil { model.log.contains("25%") }
        precondition(model.busy, "Progress must reach UI before completion")
        let start = model.installerFetchStarted!
        precondition(model.installerFetchProgress(at: start) == 0)
        precondition(model.installerFetchProgress(at: start.addingTimeInterval(60)) > 0)
        precondition(model.installerFetchProgress(at: start.addingTimeInterval(120)) >
                     model.installerFetchProgress(at: start.addingTimeInterval(60)))
        precondition(model.installerFetchProgress(at: start.addingTimeInterval(86_400)) < 1)
        precondition(model.busyMessage == "Downloading and preparing macOS 13.0…")
        await gate.open()
        try await waitUntil { model.log.contains("Installing: 90.0%") }
        precondition(model.busyMessage == "Downloading and preparing macOS 13.0…")
        precondition(model.installer == nil && model.busy && !model.log.contains("Installer ready"))
        await preparingGate.open()
        try await waitUntil { model.busyMessage == "Verifying the macOS installer…" }
        precondition(model.installer == nil && model.busy && !model.log.contains("Installer ready"))
        verificationGate.signal()
        try await waitUntil { !model.busy && !model.scanningUSB }
        precondition(model.installer == app && model.log.contains("Installer ready") && !OperationState.busy)
        precondition(model.installerFetchProgress(at: Date()) == 1)
        model.selected = volume
        model.checkAccess()
        try await waitUntil { !model.busy }
        precondition(writes.value == 0 && model.log.contains("Access passed"), "Read-only check must not invoke creation")
        model.start(volume, app, confirmed: false)
        precondition(!model.busy && writes.value == 0)
        model.start(volume, app, confirmed: true)
        try await waitUntil { model.log.contains("Copying to disk: 25%") }
        precondition(model.busy, "USB progress must be visible while creation is running")
        await creationGate.open()
        try await waitUntil { !model.busy && !model.scanningUSB }
        precondition(writes.value == 1 && model.log.contains("Completed successfully"))

        services.volumes = { throw failure }
        let failedScan = Model(services: services)
        failedScan.volumes = [volume]; failedScan.selected = volume
        failedScan.refresh()
        try await waitUntil { !failedScan.scanningUSB }
        precondition(failedScan.volumes.isEmpty && failedScan.selected == nil && failedScan.usbStatus.contains("failed"))

        services.download = { _, _ in throw failure }
        services.catalog = { throw failure }
        services.create = { _, _, _ in throw failure }
        let failed = Model(services: services)
        failed.availableInstallers = [release]
        failed.loadAvailableInstallers()
        try await waitUntil { !failed.listingInstallers }
        precondition(failed.availableInstallers.isEmpty && failed.log.contains("Unable to load"))
        failed.selectedMacOS = release; failed.installer = app
        failed.downloadInstaller()
        try await waitUntil { !failed.busy }
        precondition(failed.installer == nil && failed.log.contains("Download did not complete") && !OperationState.busy)
        services.download = { _, _ in (app, "Installing: 100%") }
        services.verify = { _ in throw failure }
        let failedVerification = Model(services: services)
        failedVerification.selectedMacOS = release
        failedVerification.downloadInstaller()
        try await waitUntil { !failedVerification.busy }
        precondition(failedVerification.installer == nil && failedVerification.log.contains("Installer verification failed"))
        precondition(!failedVerification.log.contains("Installer ready") && failedVerification.installerFetchProgress(at: Date()) == 0)
        failed.selected = volume; failed.installer = app
        failed.start(volume, app, confirmed: true)
        try await waitUntil { !failed.busy && !failed.scanningUSB }
        precondition(failed.log.contains("USB creation did not complete") && !OperationState.busy)
        print("PASS: model scan responsiveness, duplicate scan prevention, catalog loading, live progress, download selection, Yes/No confirmation, success/failure recovery, stale selection removal, and quit-protection state. All services simulated; no disks written.")
    }
}
