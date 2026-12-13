# M01-01 verification

[Issue #1](https://github.com/highoncodeine/specs/issues/1) remains open. See [Bootstrap](BOOTSTRAP.md) for toolchain and reproduction steps.

## Evidence from December 10, 2026

- Local package resolution, a clean unsigned Debug build and all three SpecsCore tests passed. The tests include fallback for unknown or missing appearance preferences.
- XCTest launched the app, found the empty Library, toggled the sidebar with the keyboard and opened Settings with Command-Comma. It found the Appearance label.
- The last UI run failed both tests. Menu type-ahead left System selected instead of Light and the audit flagged contrast in the empty state. An earlier audit also reported missing descriptions.

## December 13 follow-up

The empty-state description now uses the primary foreground style. The single-launch test selects named menu items, checks the picker value and requests the full accessibility audit in Light and Dark. It no longer tests menu type-ahead. It restores the original preference on exit.

App sources parsed and the UI test type-checked under Swift 6. Xcode package cache writes and SwiftUI macro execution were blocked in the restricted workspace. The revised app still needs a clean build and runtime verification. No GUI tests were repeated.

| Requirement | Evidence and remaining scope |
| --- | --- |
| FR-018 | The shell needs no account, network entitlement or provider. Study workflows are outside this task. |
| NFR-005 | Keyboard navigation has partial evidence. Verify picker keyboard operation, contrast, VoiceOver labels and scaled text in both appearances. |
| NFR-006 | SpecsCore imports no UI frameworks. The shared scheme and local package reference are tracked without signing credentials or user state. Provider work is deferred. |
| NFR-007 | Core tests run locally without paid services. macOS CI stays inactive until M01-08. |

The recorded host ran macOS 27.0.1 on Apple Silicon. macOS 15 runtime compatibility remains unverified.
