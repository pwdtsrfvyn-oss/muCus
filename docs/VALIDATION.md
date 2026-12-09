# muCus 1.1.1 validation

Checked December 3, 2026. Previous reports are in archive/.

| Check | Actual result |
|---|---|
| Source build | Passed: current Swift sources compiled for arm64 and x86_64; both slices verified with minimum macOS 13.0. No executable reuse. |
| Core/model regression suites | Passed twice after process-exit fix. Covers live progress, reader handshake, saved failure diagnostics, read-only access service isolation, confirmation guards and recovery. Test execution now has a 60-second timeout per suite. USB operations use fixtures or simulated services. |
| Bundle/package | Passed: version 1.1.1, identical ZIP/PKG payloads, fixed /Applications destination, upgrade metadata, no installation scripts, valid installer choices. |
| Icon | Passed: ten ICNS slots, original PNG unchanged, native welcome attachment decoded at expected size. |
| Entitlements | Verified signed automation entitlement, hardened runtime, Apple Events and removable-volume purpose descriptions. |
| Checksums | Both final artifact SHA-256 checks passed. |
| Signing | Application ad-hoc signed; installer unsigned. No Developer ID identities available. Notarization not submitted; no tickets stapled. |
| Incident | Ventura SharedSupport.dmg integrity passed. Logs reported missing automation entitlement and a removable-volume authorization/XPC error. User confirms choosing Allow. Exact exit 250 cause remains unproven. |
| Hardware testing | No USB erasure or imaging retry performed. Real elevated access check, successful imaging/boot, installed upgrade, native Intel and minimum-OS execution remain unverified. |

Select the USB and use Check USB Access first; this reads directory entries without changing USB files. Failed operations retain a private diagnostic log accessible through Show Error Log. The fixes address confirmed permission configuration and process/logging defects; successful physical media creation is not claimed.
