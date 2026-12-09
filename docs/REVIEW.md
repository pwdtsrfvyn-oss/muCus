# muCus engineering review and release gates

Reviewed and hardened December 3, 2026. No destructive disk operation or GitHub publication was performed.

## Confirmed fixes

| Priority | Finding | Resolution and evidence |
|---|---|---|
| P1 | An Apple signature alone admitted unrelated Apple tools under the createinstallmedia filename. | Require both Apple anchor and exact com.apple.InstallAssistant.createinstallmedia identifier, including inside the privileged command. Genuine Ventura tool accepted; unsigned and unrelated Apple-signed tools rejected. |
| P1 | A target selection could remain stale after a failed scan; callable creation methods relied too heavily on UI guards. | Clear failed-scan selections; validate selected target, selected installer, scan state, busy state, and explicit erase confirmation before entering the creation service. The real service checks disk identity again before authorization and the elevated command repeats identity/writability checks. Simulated model regression tests pass. |
| P2 | Command stderr could contaminate diskutil plist stdout. | Separate stderr into a private diagnostic buffer and retain it on errors. Regression tests cover clean stdout plus warning stderr and failure diagnostics. Unexpected plist root types now fail explicitly. |
| P2 | Synchronous scans and signature checks could freeze the UI. | Move them off the main actor; show scan status separately from operation logs. Test proves scans return immediately, duplicate scans are prevented, and stale selections clear on error. |
| P2 | Long downloads could cause unbounded memory growth. | Retain the latest 1 MiB of download output. Real-time delivery and bounded-buffer tests pass. |
| P2 | Normal Quit could abandon the UI during active work. | Refuse normal termination while busy. Model tests verify operation/quit-protection state is restored after success and failure. Force Quit and power loss remain outside app control. |
| P2 | Failed release builds deleted good artifacts; notarization diagnostics disappeared. | Verify private staging before publishing replacements; replace SHA256SUMS last. Deliberately failed signing configuration preserved all good artifact hashes. Retain failed notarization JSON. |
| P2 | Multiple copies with the same version were difficult to distinguish. | Add a 12-character source fingerprint to bundle metadata and native About credits; artifact verification matches it to all current Swift sources. |
| P2 | UI-state paths lacked regression coverage. | Extract Services and Model boundaries. Tests cover catalog success/failure, nonblocking and failed scans, duplicate scan prevention, live progress before completion, failed downloads, confirmation rejection, creation success/failure, and stale selection removal using simulated services. |

## Validation completed

- Core and model regression suites passed on this Apple Silicon Mac. No test fixture invokes sudo or writes a disk.
- Live Apple catalog and genuine Ventura installer validation passed separately from simulated tests.
- Final universal build completed with both arm64 and x86_64 slices and macOS 13.0 deployment commands.
- App signature integrity, all ten standard ICNS slots, source fingerprint, ZIP/PKG payload equality, checksums, fixed installation path, upgrade metadata, and absence of installer scripts passed automated verification.
- GitHub workflow YAML parsed; native Intel and Apple Silicon tests now gate packaging. GitHub-hosted jobs have not been executed in this session.
- The official PNG remains byte-for-byte unchanged.

## Remaining public-release gates

1. License gate resolved: the user authorized MIT on December 3, 2026. LICENSE, app resources, About credits, and installer terms now carry that decision.
2. Supply valid Developer ID Application/Installer identities and notarization credentials. Current app is ad-hoc signed with hardened runtime; package is unsigned; no notarization/stapling success is claimed.
3. Test actual install and installed upgrade with administrator authorization, complete download, destructive creation on explicitly authorized disposable media, and boot on a compatible Mac.
4. Test minimum macOS 13 and real Intel runtime. The local SDK still emits a compatibility-library warning for the Intel link; both slices build, but Intel execution is not verified here. Native Intel and Apple Silicon CI passed on December 9, 2026, in run 48247395610 at the extracted project commit.
5. Complete visual inspection of the latest UI, About credits, installer screens, and system icon surfaces. The computer-use service failed during the review smoke test; build and model tests do not replace visual inspection.

## Known scope limits

The app currently lists writable mounted partitions directly on external physical USB drives. APFS containers and unformatted or unmounted devices can require preparation in Disk Utility. The app does not silently format whole disks to make them appear. Both creation and download output stream live. Commands have no automatic cancellation/timeout, so a hung download can require Force Quit. Never Force Quit or remove media during an active write.

Repeated identity checks reduce device-swap risk but cannot eliminate races between checks and Apple's executable opening the target. Keep selected installers trusted and unchanged. This is an AppleScript authorization implementation, not a separately audited privileged helper. These limits remain explicit rather than hidden behind a numeric quality rating.

## Final reviewed build

Source fingerprint: `92fc1649a217`. MIT terms are included in the source, bundle, and installer. The complete release build and verification exited successfully after license approval. Distributables and updated SHA-256 checksums are in dist/. No signing, notarization, physical USB write, hardware boot, or GitHub publication is implied by these checks.

## Confirmation and imaging progress update

At the user’s request, the erase warning now uses No/Yes without text entry, while retaining target details and identity checks. The creation service is asynchronous and relays privileged output through an exclusively created log in a private directory. Core tests verify updates before completion and preserved error logs using unprivileged fixture commands. Model tests verify creation progress is visible while busy and No cannot reach the creation service. No real USB write was executed to test this update.

## Installer welcome icon verification

On December 3, 2026 the HTML image reference was replaced with a flat native RTFD welcome page. The renderer decodes a 192-pixel, 144-dpi derivative at 96 points; the original PNG is preserved unchanged in the app bundle. Full packaging checks passed, including byte comparison of the original and native decoding of the packaged attachment. The final installer introduction was opened and visually inspected: the complete official icon displays at the intended size, with readable text and no broken-image placeholder. This resolves the introduction-page visual check only; no installation or USB erasure was performed.

## Version 1.1.0 final pass

Core/model regressions, live read-only checks, version/payload/architecture verification, native installer branding, checksum checks, and stale-cache rejection passed. Clean recompilation was blocked by the Mac running out of disk space; the application sources are unchanged, so the verified source-matching universal executable was repackaged, re-signed ad-hoc, and independently revalidated as 1.1.0. The report does not claim a clean compilation, credentialed signing, notarization, or physical boot test. See VALIDATION.md for the complete current results. Original 1.0.0 distributables are archived.

## Version 1.1.1 USB failure review

The screenshot reports USB creation failure with osascript child exit 250. The Ventura installer disk image passed integrity verification. System logs reported a missing automation entitlement and a removable-volume authorization/XPC error. The user confirms choosing Allow. The exact media-tool failure remains unproven.

Added automation entitlement, permission descriptions, read-only access check, progress-reader readiness handshake and private saved diagnostics. Tests also exposed a thread-dependent process wait hang; termination callbacks now record child completion independently of task resumption. Core/model suites passed twice and the final source-compiled universal package passed payload/icon/metadata/checksum validation. No physical imaging retry or boot success claimed.
