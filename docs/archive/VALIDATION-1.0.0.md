# muCus 1.0.0 validation

Validated December 2, 2026 (America/Los_Angeles). The new project is isolated from the supplied Downloads/muCus source; the original source and icon were not modified. These artifacts are unsigned review builds pending the public-release gates below.

| Check | Actual result |
|---|---|
| Complete release pipeline | Passed: scripts/build-release.sh exited 0 and produced the PKG, app ZIP, checksums, and BUILD-STATUS.txt. |
| Live macOS catalog | Passed against Apple's real softwareupdate service: 20 full installers returned. No hardcoded OS list. |
| Download-first UI | Passed: the final packaged app launches, automatically queries Apple, displays the live version menu, and enables Download Installer after selection. |
| Live download progress | Passed a timed streaming test that receives output before process completion. Download output is delivered to the main UI as chunks arrive, carriage returns are normalized, and the log automatically scrolls. A full Apple download remains untested. |
| Full macOS download | Implemented using softwareupdate --fetch-full-installer --full-installer-version. A complete multi-gigabyte download was not executed during validation. |
| Existing installer validation | Passed against the genuine /Applications/Install macOS Ventura.app/Contents/Resources/createinstallmedia. Unsigned fake installer rejected. |
| Core tests | Passed: catalog parsing, deduplication, invalid catalog path rejection, shell injection round trips, unsigned tool rejection, command syntax, elevated identity guards, and failure propagation. No disks written. |
| Architecture slices | Verified arm64 and x86_64 with lipo. Both built successfully and both Mach-O deployment commands specify macOS 13.0. |
| Runtime platform | Native launch verified on this arm64 Mac running macOS 27.2.1. Intel runtime not verified: attempting an x86_64 test executable returned Bad CPU type in executable; Rosetta is unavailable. No native Intel Mac was available. |
| Minimum supported OS | macOS 13.0 is the preserved deployment target and installer minimum; runtime testing on macOS 13 remains pending. |
| Icon | Exact original 1254×1254 PNG preserved; SHA-256 below. All ten standard 1×/2× ICNS slots validated, covering 16 through 1024 pixels. Main-window icon visually verified on the final build. Native About icon and version 1.0.0 visually verified during the same-source packaging pass before the download UI addition. |
| Finder, Dock, Launchpad | Standard bundle icon metadata configured. Individual Finder/Dock/Launchpad appearance checks remain pending. Launchpad availability depends on the host macOS. |
| App bundle | Info.plist valid; executable and resources present; identifier org.mucus.utility; marketing/build version 1.0.0; ZIP and PKG application payloads identical. |
| Installer structure | pkgbuild/productbuild succeeded. Payload installs only Applications/muCus.app at the system root. Fixed location, non-relocatable, stable receipt org.mucus.utility.pkg, version checking and upgrade metadata verified. No installer scripts. |
| Installer choices | Apple's installer -showChoicesXML accepted the final package; output plist validated. |
| Full installation and upgrade | Not completed: sudo -n installer could not proceed because an administrator password is required. No authorization password was requested or stored. Upgrade metadata is verified; installed upgrade behavior still requires testing. |
| Installer UI | Native Installer opened, but follow-up UI inspection timed out. Welcome/readme/license/conclusion resources and branding are packaged; full visual inspection of those screens remains pending. |
| Application signature | codesign --verify --strict passed. Actual signature is ad-hoc, with hardened runtime flags 0x10002 (adhoc,runtime). No Developer ID identity or TeamIdentifier. |
| Installer signature | pkgutil --check-signature reports no signature. No valid Developer ID identities were available. |
| Notarization / stapling | Not submitted. No notary profile configured. App has no stapled ticket; package ticket validation does not succeed. No notarization claimed. |
| Gatekeeper | App assessment rejected; installer assessment rejected with source=no usable signature. These are expected for this unsigned/unnotarized build. Gatekeeper was not disabled. |
| Physical USB write | Not attempted. No external physical drive is attached. Destructive confirmation and identity checks were reviewed and tested without executing a write. |
| GitHub workflow | YAML parsed. Tag matching, test/build steps, optional temporary-keychain signing/notarization, and artifact upload configured. No GitHub-hosted execution or release publication performed. |
| License | No license supplied. License decision explicitly flagged; no open source license was invented. Icon redistribution rights also require owner confirmation. |

## Build observations

The installed Swift 6.4.2 / macOS SDK 27.2 toolchain emitted an Intel linker warning that its libswiftCompatibilityPacks.a lacks x86_64. Linking still completed, both slices passed inspection, and no architecture was falsely omitted. Intel/minimum-OS runtime testing remains an explicit release gate.

Cloud File Provider metadata initially interfered with signing in Documents. The final pipeline stages signed bundles in a private temporary directory, clears inherited metadata, verifies the package payload after extraction, and cleans the staging directory. All final artifacts come from the successful corrected build.

## Original icon fingerprint

```
5fe52da079cc6ce4ec54aeda8c2b78dbecd0a9f6fbf46c3459b9363dddca946f
```

See dist/SHA256SUMS.txt for final artifact fingerprints and dist/BUILD-STATUS.txt for signing status. The release script supports real Developer ID credentials and notarizes/staples both the app and installer when configured. Those credentialed paths cannot be claimed tested without valid credentials.

## USB discovery correction

A subsequently attached Kingston DataTraveler 3.0 (15.5 GB, disk4) exposed an incorrect diskutil key: the app used Whole rather than WholeDisk. Both discovery and privileged pre-write validation now use WholeDisk. The corrected CoreTests --usb-list passed against the real attached drive and reported Install macOS Ventura (disk4s2 on disk4). No USB writes were performed. This supersedes the earlier statement that no external disk was attached during initial validation.

## December 3 hardening pass

The final hardening pass adds Services/Model separation, deterministic model regression tests, mount/unmount refresh, model-level operation guards, and a source fingerprint in About credits. Core and model suites and the complete universal release build passed. See REVIEW.md for resolved findings and the remaining public-release gates. This supersedes earlier statements about having only core tests; it does not claim physical write, boot, credentialed signing, or latest visual verification.

## License approval

On December 3, 2026 the user explicitly chose MIT. LICENSE now contains the approved terms, also included in the app and installer. Earlier statements about a pending license are historical and superseded.

## Live USB imaging output and simpler confirmation

The warning now uses No/Yes instead of typing an identifier. Non-destructive core tests verify imaging updates before completion and preserved failure diagnostics through the same log relay used for privileged creation. Simulated model tests verify imaging progress while busy and rejected confirmation. Full universal packaging verification passed. Real privileged imaging remains untested; the attached USB was not erased.

## Installer welcome icon verification

On December 3, 2026 the HTML image reference was replaced with a flat native RTFD welcome page. The renderer decodes a 192-pixel, 144-dpi derivative at 96 points; the original PNG is preserved unchanged in the app bundle. Full packaging checks passed, including byte comparison of the original and native decoding of the packaged attachment. The final installer introduction was opened and visually inspected: the complete official icon displays at the intended size, with readable text and no broken-image placeholder. This resolves the introduction-page visual check only; no installation or USB erasure was performed.
