# Kaggle Monitor (iPhone)

A read-only SwiftUI app that watches your own Kaggle accounts: GPU/TPU quota and notebooks
(running, queued, finished, stopped), with local notifications. Tokens stay in the iPhone Keychain.

- Build on a Mac (or the GitHub Actions workflow in `.github/workflows/build-ipa.yml`, which produces an unsigned `.ipa`).
- Install the `.ipa` with Sideloadly (Windows/macOS) using your own Apple ID.
- `Package.swift` and `xtool.yml` are for building on Linux with xtool instead.

No account tokens are stored in this repository.
