# Native shell development

Open `App/macOS/specs.xcodeproj`, select the shared `specs` scheme and run on My Mac. The app bundle identifier is `dev.highoncodeine.specs`. Create or select a Library folder, then use Import Files or drop supported local files into the folder. Imported files stay local and are not yet available for extraction.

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

The existing `bash scripts/test-macos.sh` suite runs deterministic tests and a clean unsigned build. The optional `--ui` mode adds UI tests for pre-release refinement in a graphical login session. XCTest uses local ad-hoc signing for the runner. Use a fresh `SPECS_BUILD_ROOT` for its result bundle.

Package resolution uses the tracked relative local package reference (`../../Packages/SpecsCore`) and `Package.swift`. `xcodebuild -resolvePackageDependencies` resolved only local SpecsCore. With no remote dependencies Xcode generates no Package.resolved; no fabricated empty lockfile is committed. No user state, signing identity, private fixtures or build products belong in Git.

See [M01-01 verification](M01_01_VERIFICATION.md) for results and deferred verification, and [ADR 0003](adr/0003-native-shell.md) for boundaries. macOS CI runs the unsigned build and deterministic tests. The release workflow template remains inactive.

## Milestone boundary

[Milestone 0.1](MILESTONE_0_1.md) stays open until its acceptance gate passes. Production extraction, search, reviewer editing, and provider work remain later milestones.
