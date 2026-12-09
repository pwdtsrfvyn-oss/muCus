# muCus

Native macOS bootable USB installer creator. Experimental starter source, not a validated production release.

## Build
Requires macOS, Xcode command line tools and a macOS SDK supporting macOS 13 or newer.

```sh
xcode-select --install
./scripts/build-release.sh
```

Artifacts appear in `dist/`. The build targets Intel and Apple Silicon. Set VERSION and BUNDLE_ID before public distribution. Optional environment variables APP_SIGN_ID, INSTALLER_SIGN_ID and NOTARY_PROFILE enable signing and package notarization using your own credentials.

## Use
Obtain a full macOS installer from Apple, connect a backed-up USB drive, select the installer and USB volume, then confirm erasure and authorize. Only directly mounted external physical USB partitions are listed; APFS containers and unformatted drives may not appear. Format those using Disk Utility first. Output is shown after the privileged command finishes, not streamed live. Do not disconnect the drive while busy.

## Security and limitations
The selected volume is rechecked before authorization and its UUID and external status are checked again before execution. A residual device-swap race exists. The privileged AppleScript approach is a starter implementation; a production release should use an audited privileged helper and verify installer code signatures before execution. Only select trusted Apple installers. Test on disposable USB media. The source has not been compiled or tested on macOS in the generation environment. No license has been selected; choose one before public open source distribution. Unsigned packages are not notarized and may be blocked by Gatekeeper. The ZIP is not separately notarized.
