# muCus 1.1.0 — final validation

Checked December 3, 2026 (America/Los_Angeles). Previous iterative notes are preserved in archive/VALIDATION-1.0.0.md.

| Check | Result |
|---|---|
| Version consistency | Passed: VERSION, plist template, generated app marketing/build versions, package receipt, installer title, filenames, README links, and changelog use 1.1.0. |
| Core regression suite | Passed: catalog parsing, quoting/injection checks, signature rejection, stdout/stderr isolation, bounded logs, live imaging relay before completion, failure diagnostics, privileged command checks, and shell syntax. Fixtures do not write disks. |
| App-state suite | Passed: nonblocking and duplicate scans, catalog success/failure, live download and imaging progress while busy, No/Yes confirmation, creation guards, failure recovery, stale selection removal, and quit-protection state. All service operations simulated. |
| Live read-only checks | Passed: Apple returned 20 full installers; the genuine Ventura createinstallmedia passed the exact Apple signature/identifier requirement. Kingston external disk was visible to diskutil. |
| Source compilation | Clean compilation was attempted and blocked by No space left on device, including the Intel SDK module cache. Only generated project intermediates were removed. No personal files were deleted. |
| Release packaging | Passed in PREBUILT_APP_ZIP mode: reused the previously verified executable from the trusted local 1.0.0 ZIP, whose saved SHA-256 checksum matched. Application Swift sources are unchanged and their fingerprint matched 92fc1649a217. This is a version/resource-only rebuild, not a claim of successful clean compilation in this pass. |
| Cache rejection | Passed: a separately signed fixture with a mismatched source fingerprint was rejected, and all good 1.1.0 distributable hashes remained unchanged. |
| Architecture / minimum OS | Verified Mach-O arm64 and x86_64 slices; both specify macOS 13.0. Binary presence is verified; native Intel and macOS 13 execution remain untested locally. |
| App bundle / signature | Passed strict codesign verification. Application is ad-hoc signed with hardened runtime, not Developer ID signed. |
| Installer structure | Passed: fixed /Applications/muCus.app payload, stable org.mucus.utility.pkg receipt, version 1.1.0, upgrade metadata, no relocation, no installer scripts, valid installer choices. |
| Icon / welcome | Passed: ten ICNS slots, unchanged original PNG inside both app payloads, native attachment decoding at 96 points, ZIP/PKG equality. Installer 1.1.0 introduction and correct icon were visually verified in Apple's Installer. |
| MIT license | Approved by the user; full terms included in source, app bundle, and installer. |
| SHA-256 / permissions | Passed for current 1.1.0 and archived 1.0.0 artifacts. Current distributables and manifest are readable standard 0644 files. |
| Workflow | YAML parsed. Native Intel and Apple Silicon regression jobs gate packaging. No GitHub-hosted run or release publication was performed. |
| Signing / notarization | Installer is unsigned. No notarization profile configured; no submission or stapling success claimed. |
| Physical testing | No USB erasure, full media creation, boot test, or privileged installed-upgrade test performed during this pass. |

The existing application functionality is preserved, including the No/Yes warning, live download and imaging logs, automatic USB refresh, and disk identity checks. Full source compilation remains the default release path. The native welcome builder now uses a small Objective-C/AppKit tool without Swift module caches. Build cleanup continues even when a full disk prevents saving diagnostic logs.

The original icon SHA-256 remains:

```
5fe52da079cc6ce4ec54aeda8c2b78dbecd0a9f6fbf46c3459b9363dddca946f
```

Current packages and checksums are in dist/. Prior downloads and their original checksums/status are in dist/archive/1.0.0/. BUILD-STATUS.txt explicitly records executable reuse and actual signing/notarization status. Public release still requires credentialed signing/notarization and the remaining hardware/installation checks. The Mac remains very low on free disk space; clean builds and macOS downloads need additional space.
