# Changelog

## 1.2.3

- Read back Linux USB images in aligned blocks, including the exact final sectors, before verifying SHA-256.

## 1.2.2 — 2026-12-07

- Avoid opening the mounted USB volume during Linux raw ISO imaging; keep physical-device identity and image checksum checks before writing.
- Explain why Apple’s macOS media creation path still needs removable-volume access.

## 1.2.1 — 2026-12-07

- Include the selected USB identity and expected/read-back SHA-256 in raw ISO verification failures. Recommend reconnecting or trying another drive when read-back differs.


## 1.2.0 — 2026-12-07

- Download and verify Ubuntu Desktop LTS ISOs for Intel/AMD or ARM targets and Proxmox VE 9.3-1 for x86-64.
- Create bootable Linux USB media with explicit whole-drive erase confirmation, live byte progress, and read-back checksum verification.

## 1.1.19 — 2026-12-04

- Simplify USB progress and show an activity bar when the estimate runs out before Apple confirms completion.

## 1.1.18 — 2026-12-04

- Hide the matching Apple installer after verification even if it was already running.

## 1.1.17 — 2026-12-04

- Discover full Apple installers in Applications and offer them in the installer picker.
- Hide a newly launched installer matching the completed download when macOS allows it.

## 1.1.16 — 2026-12-03

- Flag USB destinations smaller than the installer image before asking for administrator access.
- Recommend a USB size for each macOS version using the size from Apple’s catalog.

## 1.1.13 — 2026-12-03

- Center the logo on the native installer welcome page.

## 1.1.12 — 2026-12-03

- Show one smoothly animated estimate for downloading and preparing the installer. Keep raw Apple output under Show Details and fill the bar only after verification succeeds.
- Use the original PNG directly as a small 20-point header mark, without macOS icon framing.

## 1.1.9 — 2026-12-03

- Default to a 380 × 620 point portrait window and display the original application icon at 64 points in the header.

## 1.1.8 — 2026-12-03

- Open in a compact 420 × 540 point window and stack installer controls for the narrower layout.

## 1.1.7 — 2026-12-03

- Label Apple’s download and installer preparation separately. Show Installer ready only after verification succeeds.

## 1.1.6 — 2026-12-03

- Show an animated estimate from startup, using a five-minute preparation allowance and adjusting copy speed as readings arrive. Reserve 100% for successful creation.

## 1.1.4 — 2026-12-03

- Combine installer selection and USB selection into two setup cards, with a safe default in the erase confirmation.
- Add a dedicated progress screen with reported stages, a monotonic overall bar, rolling copy ETA, expandable terminal output, and explicit success or failure.

## 1.1.3 — 2026-12-03

- Run Apple’s media tool with a pseudo-terminal so terminal-style progress can reach the in-app log. Preserve failure exit codes.

## 1.1.2 — 2026-12-03

- Launch USB checks and imaging from muCus using sudo instead of AppleScript authorization. Keep disk verification, erase confirmation and in-app progress.

## 1.1.1 — 2026-12-03

- Fix asynchronous process completion hanging after a child exits; add regression execution timeouts.

- Add the automation entitlement requested by macOS for the hardened app and clear removable-volume permission wording.
- Add a read-only USB access check and verify volume readability before starting media creation.
- Require the GUI progress reader to connect before starting the authorized operation.
- Preserve user-owned private diagnostic logs and provide a Show Error Log button after failures.


## 1.1.0 — 2026-12-03

- Add verified source-matched executable reuse for version/resource-only packaging; reject stale cached sources and record reuse explicitly.
- Reduce installer build overhead with a native Objective-C/AppKit helper; make failure cleanup resilient to disk exhaustion and publish artifacts with standard readable permissions.

- Finalize the download-first native macOS workflow with live Apple catalog data.
- Stream download and USB imaging output in the GUI.
- Use a clear No/Yes erase warning while retaining disk identity and writability checks.
- Refresh USB detection automatically and recover from scan/operation failures.
- Embed correctly sized installer branding and preserve the exact original icon PNG.
- Include MIT licensing, tested app-state boundaries, and verified universal release packaging.


## 1.0.0

- Fix the installer welcome icon using a native embedded rich-text resource with verified display size; preserve the original supplied PNG.

- Simplify erasure confirmation to No/Yes while identifying the destination; stream USB imaging progress and errors into the GUI.

- Adopt the MIT License with explicit user approval; include full terms in the source, app bundle, and installer.

- Add deterministic application-state regression tests using injectable services, automatically refresh USB discovery after mount/unmount, enforce creation guards in the model, add a source fingerprint to About credits, and gate CI packaging on native Intel and Apple Silicon test jobs.

- Review fixes: validate the specific Apple media tool identifier, isolate command diagnostics from plist output, scan USB off the main thread, clear stale failed-scan selections, exclude read-only destinations, bound download log memory, prevent normal Quit during operations, and preserve good artifacts on failed builds.

- Fix USB discovery and privileged validation to use diskutil’s WholeDisk field.

- Stream Apple installer download progress live with automatic scrolling.

- Load Apple’s live installer catalog on launch; download the selected version with softwareupdate before USB creation.
- Preserve the native SwiftUI installer chooser, external USB volume discovery, administrator authorization, and operation output.
- Add the exact supplied application icon throughout the app bundle and installer welcome page.
- Build and verify Intel and Apple Silicon slices with a macOS 13 minimum.
- Require a typed destination identifier; show volume and parent disk details; freeze controls during creation.
- Verify Apple’s createinstallmedia signature and recheck volume UUID, mount point, physical USB parent, size, and connection identity before writing.
- Add branded, script-free upgrade installer, checksums, optional Developer ID signing, notarization, stapling, and tag-triggered build artifacts.
- Document the outstanding license decision and actual validation limits.
