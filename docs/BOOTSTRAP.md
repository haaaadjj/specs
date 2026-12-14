# Native shell development

M01-01 implements only the native app shell and shared core. Open `App/macOS/specs.xcodeproj`, select the shared `specs` scheme and run on My Mac. The app bundle identifier is `dev.highoncodeine.specs`. The Library empty state and appearance Settings are functional; adding materials is not available.

## Verified development toolchain

Recorded 2026-12-10 on Apple Silicon (`arm64`):

| Component | Actual value |
|---|---|
| Xcode | 27.2 (27B52) |
| Swift compiler | 6.4.2, project language mode Swift 6 |
| macOS SDK | 27.2 |
| Host OS | macOS 27.0.1 (26A434) |
| App deployment target | macOS 15.0 |
| App architectures | arm64 only |
| Developer directory | `/Applications/Xcode.app/Contents/Developer` |

First-launch readiness passed. macOS 15 runtime behavior, Intel, iOS/iPadOS and other Xcode versions have not been tested. The deployment target is a compile-time baseline, not a runtime compatibility claim. No launch performance benchmark is claimed.

## Targeted local validation

```sh
xcodebuild -project App/macOS/specs.xcodeproj -scheme specs -configuration Debug \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO build
```

For relevant SpecsCore changes, run essential tests with `swift test --package-path Packages/SpecsCore --filter <test>`, using the applicable test or suite name. Repository hygiene and PR title checks run in GitHub CI.

The existing `bash scripts/test-macos.sh` suite is reserved for review. It runs SpecsCore tests, a clean unsigned build, and UI tests in a graphical login session. XCTest uses local ad-hoc signing for the runner. Use a fresh `SPECS_BUILD_ROOT` for its result bundle.

Package resolution uses the tracked relative local package reference (`../../Packages/SpecsCore`) and `Package.swift`. `xcodebuild -resolvePackageDependencies` resolved only local SpecsCore. With no remote dependencies Xcode generates no Package.resolved; no fabricated empty lockfile is committed. No user state, signing identity, private fixtures or build products belong in Git.

See [M01-01 verification](M01_01_VERIFICATION.md) for results and deferred verification, and [ADR 0003](adr/0003-native-shell.md) for boundaries. macOS CI activation belongs exclusively to M01-08. The macOS and release workflow templates remain inactive.

## Next task boundary

M01-02 is the storage migration/recovery spike and requires a separate assignment. Do not implement persistence, folder CRUD, import, editor/extraction spikes or providers as part of the shell. [Milestone 0.1](MILESTONE_0_1.md) stays open until all its tasks and exit gates pass.
