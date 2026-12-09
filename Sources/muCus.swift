import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var model = Model()

    private func driveName(_ drive: USBVolume) -> String {
        let size = ByteCountFormatter.string(fromByteCount: drive.diskSize, countStyle: .file)
        return "\(drive.mediaName) · \(size)"
    }

    private func driveSummary(_ drive: USBVolume) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(driveName(drive)).font(.headline)
            Text("\(drive.name) · /dev/\(drive.id)").foregroundStyle(.secondary)
        }
    }

    private var installerCard: some View {
        GroupBox("1. Choose an installer") {
            VStack(alignment: .leading, spacing: 12) {
                if let iso = model.ubuntuISO, !model.changingInstaller {
                    HStack {
                        Label(iso.url.lastPathComponent, systemImage: "checkmark.seal.fill")
                        Spacer()
                        Button("Change…") { model.changeLinuxISO() }
                    }
                    Text("SHA-256 verified · \(ByteCountFormatter.string(fromByteCount: iso.size, countStyle: .file))")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let installer = model.installer, !model.changingInstaller {
                    HStack {
                        Label(installer.deletingPathExtension().lastPathComponent, systemImage: "checkmark.circle")
                        Spacer()
                        Button("Change…") { model.changingInstaller = true; model.discoverInstallers() }
                    }
                } else {
                    if !model.localInstallers.isEmpty {
                        Menu("Use installer from Applications") {
                            ForEach(model.localInstallers, id: \.self) { url in
                                Button(url.deletingPathExtension().lastPathComponent) { model.chooseInstaller(url) }
                            }
                        }
                        Divider()
                    }
                    Text("Download from Apple").font(.headline)
                    Picker("macOS version", selection: $model.selectedMacOS) {
                        Text(model.listingInstallers ? "Checking Apple…" : "Select a macOS version")
                            .tag(Optional<MacOSInstaller>.none)
                        ForEach(model.availableInstallers) { item in
                            Text("\(item.label) \(item.recommendedUSBLabel)").tag(Optional(item))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let selected = model.selectedMacOS {
                        Text(selected.recommendedUSBLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Refresh List") { model.loadAvailableInstallers() }.disabled(model.listingInstallers)
                        Spacer()
                        Button("Download") {
                            model.changingInstaller = false
                            model.downloadInstaller()
                        }.disabled(model.listingInstallers || model.selectedMacOS == nil)
                    }
                    Divider()
                    HStack {
                        Button("Choose existing installer…") {
                            model.changingInstaller = false
                            model.choose()
                        }
                        Spacer()
                        if model.changingInstaller {
                            Button("Cancel") { model.changingInstaller = false }
                        }
                    }
                }
                Menu("Download Linux installer") {
                    Button("Ubuntu Desktop LTS · Intel / AMD (64-bit)") { model.downloadLinux(.ubuntu(.amd64)) }
                    Button("Ubuntu Desktop LTS · ARM (64-bit)") { model.downloadLinux(.ubuntu(.arm64)) }
                    Divider()
                    Button("Proxmox VE 9.3-1 · x86-64 · 1.80 GB · Nov 25, 2026") { model.downloadLinux(.proxmox) }
                }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var driveCard: some View {
        GroupBox("2. Choose a USB drive") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Picker("USB drive", selection: $model.selected) {
                        Text("Select a USB drive").tag(Optional<USBVolume>.none)
                        ForEach(model.volumes) { drive in
                            Text("\(driveName(drive)) · \(drive.id)").tag(Optional(drive))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Refresh") { model.refresh() }.disabled(model.scanningUSB)
                }
                if let drive = model.selected { driveSummary(drive) }
                else { Text(model.usbStatus).font(.caption).foregroundStyle(.secondary) }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(model.log).font(.system(.body, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                Color.clear.frame(height: 1).id("logEnd")
            }
            .onAppear { proxy.scrollTo("logEnd", anchor: .bottom) }
            .onChange(of: model.log) { _ in proxy.scrollTo("logEnd", anchor: .bottom) }
        }.frame(minHeight: 100).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            installerCard.disabled(model.busy)
            driveCard.disabled(model.busy)
            if model.busy {
                if let transfer = model.ubuntuBytes, transfer.total > 0 {
                    ProgressView(value: Double(min(transfer.received, transfer.total)), total: Double(transfer.total)) {
                        Text(model.busyMessage)
                    } currentValueLabel: {
                        Text(ByteCountFormatter.string(fromByteCount: transfer.received, countStyle: .file))
                    }
                } else if model.installerFetchStarted != nil {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let value = model.installerFetchProgress(at: context.date)
                        ProgressView(value: value, total: 1) {
                            Text(model.busyMessage)
                        } currentValueLabel: {
                            Text("Estimated").font(.caption).foregroundStyle(.secondary)
                        }
                        .animation(.linear(duration: 1), value: value)
                    }
                } else {
                    HStack { ProgressView().controlSize(.small); Text(model.busyMessage) }
                }
                Toggle("Show Details", isOn: $model.showDetails).toggleStyle(.checkbox)
                if model.showDetails { logView }
            } else if model.fetchedInstallerReady {
                ProgressView(value: 1, total: 1) { Text("Installer ready") }
            } else {
                Text(model.log.split(separator: "\n").last.map(String.init) ?? "")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            if let iso = model.ubuntuISO, !model.busy {
                Button("Show ISO in Finder") { NSWorkspace.shared.activateFileViewerSelecting([iso.url]) }
            }
            Spacer(minLength: 0)
            HStack {
                if model.ubuntuISO != nil {
                    Button("Verify USB") { model.verifySelectedUSB() }
                        .disabled(model.busy || model.selected == nil || model.scanningUSB)
                }
                Spacer()
                Button("Create Bootable USB") {
                    model.pendingTarget = model.selected
                    model.pendingInstaller = model.installer
                    model.pendingISO = model.ubuntuISO
                    model.confirm = true
                }.buttonStyle(.borderedProminent)
                    .disabled(model.busy || model.selected == nil || (model.installer == nil && model.ubuntuISO == nil) || model.scanningUSB)
            }
        }
        .sheet(isPresented: Binding(get: { model.verificationReport != nil },
                                    set: { if !$0 { model.verificationReport = nil } })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("USB verification").font(.headline)
                ScrollView {
                    Text(model.verificationReport ?? "").font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Done") { model.verificationReport = nil }.keyboardShortcut(.defaultAction)
            }.padding().frame(width: 390, height: 360)
        }
    }

    private func operation(_ result: Model.ImagingResult, _ drive: USBVolume) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            driveSummary(drive)
            switch result {
            case .running:
                if model.imagingISO {
                    VStack(alignment: .leading, spacing: 8) {
                        if model.busyMessage.hasPrefix("Verifying") {
                            Label("Verifying USB contents", systemImage: "checkmark.shield")
                                .font(.headline)
                            ProgressView().progressViewStyle(.linear)
                            Text("Checking the written drive against the verified ISO.").foregroundStyle(.secondary)
                        } else {
                            Text("Writing installer ISO to USB").font(.headline)
                            if let transfer = model.ubuntuBytes, transfer.total > 0 {
                                let fraction = min(0.99, Double(transfer.received) / Double(transfer.total))
                                ProgressView(value: fraction)
                                Text("\(Int(fraction * 100))% · \(ByteCountFormatter.string(fromByteCount: transfer.received, countStyle: .file)) written")
                                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            } else {
                                ProgressView().progressViewStyle(.linear)
                                Text("Starting the USB write…").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("Keep the USB connected until verification finishes.").foregroundStyle(.secondary)
                } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let estimate = model.imaging.displayEstimate(at: context.date)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.imaging.stage).font(.headline)
                        if let estimate {
                            ProgressView(value: estimate, total: 100)
                                .accessibilityLabel("Estimated USB progress")
                                .animation(.linear(duration: 1), value: estimate)
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .accessibilityLabel("USB creation in progress")
                        }
                        HStack {
                            Text(model.imaging.activity(at: context.date)).monospacedDigit()
                            Spacer()
                            if estimate != nil, let eta = model.imaging.eta(at: context.date) {
                                Text(eta).monospacedDigit()
                            } else {
                                Text("Waiting for Apple")
                            }
                        }.font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Text("Keep the USB connected until creation finishes.").foregroundStyle(.secondary)
                }
            case .ready:
                Label("USB installer is ready", systemImage: "checkmark.circle.fill").font(.title2)
                ProgressView(value: 100, total: 100)
                Text("You can eject the drive in Finder.").foregroundStyle(.secondary)
            case .failed:
                Label("USB creation didn’t finish", systemImage: "exclamationmark.triangle").font(.title2)
                Text(model.imagingFailureMessage ?? "Open Show Details to see why Apple couldn’t create the USB installer.")
                    .foregroundStyle(.secondary)
            }
            Toggle("Show Details", isOn: $model.showDetails).toggleStyle(.checkbox)
            if model.showDetails { logView }
            Spacer(minLength: 0)
            HStack {
                if let url = model.diagnosticLogURL {
                    Button("Show Error Log") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Spacer()
                if result != .running {
                    Button("Back to Setup") { model.imagingResult = nil }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var confirmationMessage: String {
        guard let drive = model.pendingTarget else { return "" }
        if let iso = model.pendingISO {
            return "Writing \(iso.url.lastPathComponent) to \(drive.mediaName) · \(ByteCountFormatter.string(fromByteCount: drive.diskSize, countStyle: .file)) (/dev/\(drive.wholeDisk)) will erase the entire physical USB drive, including every partition. The image will be read back and verified before muCus reports success."
        }
        return "All data on the volume \(drive.name) (/dev/\(drive.id)) will be permanently erased. It is on \(driveName(drive)) (/dev/\(drive.wholeDisk))."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                if let url = Bundle.main.url(forResource: "muCus", withExtension: "png"),
                   let logo = NSImage(contentsOf: url) {
                    Image(nsImage: logo)
                        .resizable().scaledToFit().frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                }
                Text("muCus").font(.title2.bold())
            }
            if let result = model.imagingResult, let drive = model.imagingTarget {
                operation(result, drive)
            } else {
                setup
            }
        }
        .padding(16)
        .frame(minWidth: 380, minHeight: 500)
        .onAppear { model.refresh(); model.loadAvailableInstallers(); model.discoverInstallers() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in model.refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in model.refresh() }
        .alert(model.pendingISO == nil ? "Erase this USB volume?" : "Erase this entire USB drive?", isPresented: $model.confirm) {
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            Button("Erase and Create", role: .destructive) {
                if let target = model.pendingTarget, let installer = model.pendingInstaller {
                    model.showDetails = false
                    model.start(target, installer, confirmed: true)
                } else if let target = model.pendingTarget, let iso = model.pendingISO {
                    model.showDetails = false
                    model.startISO(target, iso, confirmed: true)
                }
            }
        } message: { Text(confirmationMessage) }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard OperationState.busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "An operation is still running"
        alert.informativeText = "Keep muCus open until the download or USB operation finishes."
        alert.addButton(withTitle: "Keep Open")
        alert.runModal()
        return .terminateCancel
    }
}

@main struct MuCusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("muCus", id: "compact-main") { ContentView() }
            .defaultSize(width: 380, height: 620)
            .windowResizability(.contentMinSize)
    }
}
