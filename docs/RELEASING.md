# Building and reviewing a release

The authoritative source supplied for this work is a native SwiftUI app with no third-party package dependencies. Core.swift contains process/disk utilities, Services.swift contains live command boundaries, Model.swift owns application state, and muCus.swift provides the native view and app delegate. The build uses swiftc for macOS 13 arm64 and x86_64, lipo to merge and verify, sips/iconutil for standard ICNS, pkgbuild for a fixed /Applications payload, and productbuild for installer presentation. The download-first flow queries Apple’s live catalog and fetches the selected full installer using softwareupdate. The existing local installer chooser remains available; no external worker is added.

## Local build

Run `./scripts/test.sh`, then `./scripts/build-release.sh`. Version defaults to VERSION (1.2.5). Update VERSION before tagging. The bundle ID is preserved as `org.mucus.utility`; the receipt ID is `org.mucus.utility.pkg`. Keep both stable for upgrades. The app retains a macOS 13.0 deployment target.

The build stages app bundles in a private temporary directory and removes that directory on exit, avoiding cloud File Provider metadata during signing. Compiler caches remain under build/. Artifacts live in dist/. Checksums cover the version being built. Application signing identities are auto-selected only if unambiguous. You can explicitly set:

```sh
APP_SIGN_ID='Developer ID Application: Your Name (TEAMID)' \
INSTALLER_SIGN_ID='Developer ID Installer: Your Name (TEAMID)' \
NOTARY_PROFILE='your-keychain-profile' \
REQUIRE_SIGNING=1 ./scripts/build-release.sh
```

DEVELOPER_ID_APPLICATION and DEVELOPER_ID_INSTALLER are accepted aliases. Configure your real credentials using `xcrun notarytool store-credentials`. If the profile is stored in a custom keychain, set NOTARY_KEYCHAIN to its path. Never commit them. App signing uses hardened runtime and a secure timestamp. No debug or library-validation exceptions are requested. The build notarizes and staples the app first, packages the stapled app in both ZIP and PKG, then notarizes, staples, and validates the installer. Any signing/notarization failure stops the build. Without credentials the app is explicitly ad-hoc signed and the installer unsigned. A Developer ID signed build without NOTARY_PROFILE is still unnotarized.

See [Apple’s notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## CI

The tag workflow builds on `macos-15`, compiles both architectures, verifies the payload, and uploads Actions artifacts. It has read-only repository permissions and never creates a GitHub Release. Version tags must match VERSION. See [GitHub runner labels](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) and the official [checkout](https://github.com/actions/checkout) and [artifact action](https://github.com/actions/upload-artifact).

Optional repository secrets: CERT_P12_BASE64 (P12 containing both Developer ID identities and private keys), CERT_P12_PASSWORD, APP_SIGN_ID, INSTALLER_SIGN_ID, NOTARY_APPLE_ID, NOTARY_PASSWORD (app-specific password), and NOTARY_TEAM_ID. All are required if signing is configured. CI imports them into a temporary keychain and deletes it at completion. Unsigned CI builds remain clearly labeled in BUILD-STATUS.txt. Actions artifacts are not permanent release download URLs.

## Manual release gates

Preserve the approved MIT license and supplied artwork attribution. Configure the real GitHub repository, private security reporting, and download links. Review the validation report; test fresh install and upgrade, icons in Finder/Dock/Launchpad where provided by macOS, About window, cancellation, minimum macOS, and native operation on Intel and Apple Silicon. Use only disposable USB media for a complete media creation test and verify it boots a compatible Mac. Binary slice verification does not replace those tests.

Verify codesign, pkgutil signature, Gatekeeper assessments, and stapled tickets for the final signed files. Review the notarization logs. Only publish after explicit release authorization. Keep the PKG, ZIP, SHA256SUMS.txt, and BUILD-STATUS.txt together. Unsigned local builds are review artifacts pending signing and runtime release gates.

Release outputs are built and verified in private staging before replacing distributables. Failed builds preserve the last verified package and ZIP. Each published file uses a same-filesystem rename, with SHA256SUMS.txt replaced last; consumers should retry checksum verification if reading during publication. Failed notarization JSON is retained under build/notary-logs-VERSION/ for diagnosis.

The CI test job runs both core and simulated model suites natively on macos-15 and macos-15-intel before packaging. This configuration is not a claim that a GitHub run has occurred. Every bundle records a SHA-256 source fingerprint in MuCusBuildRevision and native About credits; verification compares it with the current source files.

The installer welcome page is a single-file native RTFD resource. scripts/create-installer-welcome.m embeds a 192-pixel / 144-dpi display derivative of the supplied PNG, verifies a decoded 96-point attachment, and retains the original unchanged as a separate packaged resource. This avoids HTML relative-image failures and oversized native attachments. verify-release.sh decodes the packaged welcome and checks the packaged original against the source.


## Version-only rebuild with a verified local executable

Normal builds compile both architectures from source. A version/resource-only update can explicitly reuse a trusted local release ZIP:

```sh
PREBUILT_APP_ZIP="$PWD/dist/archive/1.0.0/muCus-1.0.0-universal.zip" ./scripts/build-release.sh
```

Use only your own previously verified artifacts and check their saved checksums first. This option verifies the cached app signature and compares its application-source fingerprint with the current Swift sources; a mismatch is fatal. The fingerprint is a stale-cache check, not a substitute for trusting the input archive. The new bundle is regenerated, re-signed, packaged, and fully verified. BUILD-STATUS.txt records reuse explicitly. It never bypasses architecture, source, version, icon, license, payload, or checksum checks. Cloud-backed inputs are materialized into private local staging before extraction.

The welcome-page build/verification helper is compiled with clang/AppKit without module caches. Generated release files are published with standard 0644 permissions. Failed builds preserve good artifacts, and cleanup still runs if disk space prevents saving diagnostics.
