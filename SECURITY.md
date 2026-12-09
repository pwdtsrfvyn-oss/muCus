# Security

## Reporting

Until a repository security contact is configured, do not post exploit details publicly. Use GitHub’s private vulnerability reporting on the eventual repository if enabled, or contact the repository owner privately. A private reporting address has not been supplied.

## Trust and privileges

muCus runs as a normal user. The installer installs only muCus.app into /Applications and has no installation scripts, background services, launch agents, or privileged helper. macOS Installer may require standard administrator authorization to write /Applications. Media creation separately requests administrator authorization through macOS sudo to run Apple’s signed createinstallmedia.

The app verifies that createinstallmedia satisfies both `anchor apple` and the exact identifier `com.apple.InstallAssistant.createinstallmedia`, requires explicit Erase and Create confirmation naming the target, snapshots the selected target, and rechecks identity before and inside the elevated operation. The elevated checks include volume UUID, device identifier, mount point, parent whole disk, external status, physical status, USB protocol, device tree path, media name, capacity, and volume writability. Every dynamic shell value is quoted. It refuses arbitrary executables with invalid Apple signatures.

Back up the entire USB drive. Never unplug or swap devices during authorization or writing. macOS device names can be reused; identity checks reduce but cannot eliminate races between validation and execution. The selected installer and its parent directories must remain trusted and unchanged. This release does not install an audited persistent privileged helper.

The app uses no analytics. It invokes Apple’s softwareupdate to query the live installer catalog and download the selected macOS version directly from Apple. No application update server or third-party download host is used. The selected Apple installer may perform its own operations. Download and creation output stream into the GUI; errors report failure rather than success. Closing the app is not a safe way to cancel an operation already running with elevated privileges.

## Release verification

Check SHA256SUMS.txt, BUILD-STATUS.txt, `pkgutil --check-signature`, `codesign -dv --verbose=4`, and `spctl --assess --verbose=4`. Ad-hoc signatures are local integrity signatures and provide no developer identity or notarization. Unsigned builds may be blocked by Gatekeeper; do not disable Gatekeeper globally.

The build script uses Developer ID and hardened runtime when valid identities are available. Notarization requires NOTARY_PROFILE. Both the app and package must be accepted and their stapled tickets validated before a build claims notarization. Follow [Apple’s notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

Normal Quit is refused while an operation is active so an authorized write is not silently abandoned. Force Quit and power loss cannot be prevented. Download output retains the latest 1 MiB to bound memory. USB scans and installer validation run off the main UI thread.

USB creation progress is relayed through a unique private directory (0700). The privileged shell exclusively creates its log with noclobber and redirects its own output there; it does not open a caller-precreated output file as root. The GUI reads the log until the authorized process finishes, retaining at most the last 1 MiB in memory. A progress-read failure does not abandon a running privileged writer. No persistent helper or installer script is added.

The app retains removable-volume purpose text. Its native secure password field authorizes sudo for the signed-in administrator. The password is passed through a private stdin pipe, never placed in arguments or logs, and the elevated command starts with stdin closed to that pipe. It does not change macOS privacy settings. Creation checks directory readability as the user and through administrator authorization before invoking Apple’s media tool.

The elevated command waits for the GUI progress reader before starting. Failure diagnostics are retained as user-owned 0600 files in ~/Library/Logs/muCus; Show Error Log reveals them. Logs may include paths and disk identifiers; review before sharing.
