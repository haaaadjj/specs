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

## Reproduce the checks

```sh
python3 scripts/check_repo.py
python3 -m unittest discover -s scripts/tests -v
bash scripts/test-macos.sh
```

The macOS script runs SpecsCore tests, a clean unsigned Debug build, then UI tests with local ad-hoc signing in a separate build directory. It prints the retained evidence directory. A logged-in graphical macOS session and permission for Xcode UI testing are required. No paid endpoints, credentials, developer team or signing certificate are needed. Use a fresh `SPECS_BUILD_ROOT` to choose an evidence location; the result bundle must not already exist.

An entirely unsigned XCTest runner was killed by macOS before it established a connection on this host. Ad-hoc signing is therefore used only for local execution; the unsigned build gate remains separate. This is not distribution signing or notarization. A retry in the original runner output directory also encountered a linker file-access error; a fresh directory resolved that problem.

Package resolution uses the tracked relative local package reference (`../../Packages/SpecsCore`) and `Package.swift`. `xcodebuild -resolvePackageDependencies` resolved only local SpecsCore. With no remote dependencies Xcode generates no Package.resolved; no fabricated empty lockfile is committed. No user state, signing identity, private fixtures or build products belong in Git.

See [M01-01 verification](M01_01_VERIFICATION.md) for actual results and open acceptance criteria, and [ADR 0003](adr/0003-native-shell.md) for boundaries. macOS CI activation belongs exclusively to M01-08; the application/release workflow templates remain inactive.

## Next task boundary

M01-02 is the storage migration/recovery spike and requires a separate assignment. Do not implement persistence, folder CRUD, import, editor/extraction spikes or providers as part of the shell. [Milestone 0.1](MILESTONE_0_1.md) stays open until all its tasks and exit gates pass.
