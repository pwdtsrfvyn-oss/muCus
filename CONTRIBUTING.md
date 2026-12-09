# Contributing

The project is licensed under MIT. Contributions must be compatible with the license in LICENSE.

Use macOS 13 or later and Xcode Command Line Tools (`xcode-select --install`). No external package manager is required. Run:

```sh
./scripts/test.sh
./scripts/build-release.sh
./scripts/verify-release.sh
```

Core.swift handles process execution, disk discovery, quoting, installer validation, and the privileged command. Services.swift defines the real command boundaries; Model.swift owns the tested application state; muCus.swift contains the native view and application delegate. CoreTests and ModelTests run without sudo or USB writes. Keep UI changes native and preserve all existing application behavior. Never test destructive paths against a drive containing valuable data.

A release requires: real USB testing on disposable media, minimum supported macOS and both hardware families, fresh install and upgrade checks, icon/UI inspection, Developer ID and Gatekeeper verification, and a documented license. See docs/RELEASING.md. Submit small pull requests explaining behavior and validation; never commit certificates, passwords, profiles, or signing private keys.
