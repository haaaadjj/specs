# M01-01 verification

[Issue #1](https://github.com/highoncodeine/specs/issues/1) remains open. See [Bootstrap](BOOTSTRAP.md) for toolchain and reproduction steps.

## Evidence from December 10, 2026

- Local package resolution, a clean unsigned Debug build and all three SpecsCore tests passed. The tests include fallback for unknown or missing appearance preferences.
- XCTest launched the app, found the empty Library, toggled the sidebar with the keyboard and opened Settings with Command-Comma. It found the Appearance label.
- The last UI run failed both tests. Menu type-ahead left System selected instead of Light and the audit flagged contrast in the empty state. An earlier audit also reported missing descriptions.

## December 13 follow-up

A clean unsigned arm64 Debug build passed on Xcode 27.2 and macOS 27.0.1. The first focused runtime test verified launch, the Library empty state, the sidebar keyboard shortcut, Command-Comma, the Appearance label, and Light selection. The Light audit stopped on an unlabeled native window content group.

The window content labels now attach to the native content views. The earlier SwiftUI labels described groups inside those views. One focused XCTest run rebuilt the app and verified launch, the sidebar shortcut, Command-Comma, and the picker values Light, Dark and System. The full audits ran in both appearances and showed **Appearance settings** and **Library workspace** on the native groups.

The test failed with 13 findings across the two audits. XCTest flagged unlabeled Library sidebar and detail groups, a missing accessibility action on the Appearance picker, and contrast concerns on Library text and the Settings description. The audit reports all findings and continues through both appearances. The PR remains a draft.

## Remaining manual accessibility checks

- **VoiceOver in Light and Dark.** Navigate between the Library sidebar and detail, read the empty state, and open Settings. Confirm the regions have meaningful labels, the picker announces its current value and supports activation, and focus returns predictably when Settings closes.
- **Keyboard-only picker operation.** With Full Keyboard Access enabled, reach the picker by keyboard, select System, Light and Dark using the native menu, and confirm the selection and focus indicator. [Apple's accessibility settings guide](https://support.apple.com/guide/mac-help/change-accessibility-settings-mchlp1400/mac)
- **Scaled typography.** At 13-inch laptop size, try larger macOS accessibility text settings in Light and Dark. Record whether Library and Settings text scales, wraps without clipping, and leaves controls reachable at the smallest usable window size. [Apple's guidance on enlarging text](https://support.apple.com/guide/mac-help/accessibility-features-for-vision-mchl67c83f41/mac)
- **macOS 15 compatibility.** Launch on an Apple Silicon Mac running macOS 15 and repeat the keyboard, VoiceOver, appearance and larger-text checks. Record the exact OS version and results. The deployment target is 15.0. The verified host ran macOS 27.0.1.

| Requirement | Evidence and remaining scope |
| --- | --- |
| FR-018 | The shell needs no account, network entitlement or provider. Study workflows are outside this task. |
| NFR-005 | Open. Resolve the remaining audit findings and complete the manual checks above. |
| NFR-006 | SpecsCore imports no UI frameworks. The shared scheme and local package reference are tracked without signing credentials or user state. Provider work is deferred. |
| NFR-007 | Core tests run locally without paid services. macOS CI stays inactive until M01-08. |
