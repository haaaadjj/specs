# M01-01 verification

The shell was delivered through [PR #10](https://github.com/highoncodeine/specs/pull/10) and tracked in [issue #1](https://github.com/highoncodeine/specs/issues/1). See [Bootstrap](BOOTSTRAP.md) for the toolchain and build command.

## Revised acceptance on December 14, 2026

The owner approved completing M01-01 against the functional shell, unsigned build, core invariant, and repository CI gate. One targeted unsigned arm64 Debug build passed on Xcode 27.2 and macOS 27.0.1. The prior functional launch and picker evidence and the three passing unchanged SpecsCore tests were reused. Existing UI tests remain tracked.

[Issue #11](https://github.com/highoncodeine/specs/issues/11) tracks deferred UI automation, accessibility audits, VoiceOver, keyboard-only picker operation, typography, and macOS 15 runtime verification. **NFR-005 remains open.**

## Evidence from December 10, 2026

- Local package resolution, a clean unsigned Debug build and all three SpecsCore tests passed. The tests include fallback for unknown or missing appearance preferences.
- XCTest launched the app, found the empty Library, toggled the sidebar with the keyboard and opened Settings with Command-Comma. It found the Appearance label.
- The last UI run failed both tests. Menu type-ahead left System selected instead of Light and the audit flagged contrast in the empty state. An earlier audit also reported missing descriptions.

## December 13 follow-up

A clean unsigned arm64 Debug build passed on Xcode 27.2 and macOS 27.0.1. The first focused runtime test verified launch, the Library empty state, the sidebar keyboard shortcut, Command-Comma, the Appearance label, and Light selection. The Light audit stopped on an unlabeled native window content group.

The window content labels now attach to the native content views. The earlier SwiftUI labels described groups inside those views. One focused XCTest run rebuilt the app and verified launch, the sidebar shortcut, Command-Comma, and the picker values Light, Dark and System. The full audits ran in both appearances and showed **Appearance settings** and **Library workspace** on the native groups.

### Findings reviewed from existing diagnostics

The last XCTest on Xcode 27.2 and macOS 27.0.1 reached both appearances and verified the Light, Dark and System picker values. The Settings explanation contrast warning cleared after switching from secondary to default foreground. The test still reported 12 audit findings and two geometry failures.

| Classification | Evidence |
| --- | --- |
| Confirmed app-controlled issues, already corrected | The native window content groups previously lacked descriptions. Both now appear labeled in the audit output. The Settings explanation warning cleared after the app removed its secondary text styling. The current evidence shows no additional confirmed app defect. |
| Potential native limitation, 4 reports | The Library sidebar and detail groups are unnamed direct children of the native `NavigationSplitView` in Light and Dark. The Sidebar outline and empty-state text are exposed within them. VoiceOver navigation and announcements remain unverified. |
| Potential native limitation, 2 reports | XCTest reports a missing action on the standard Appearance menu picker in Light and Dark. Its label, value, and mouse operation were observed. Assistive activation and keyboard-only operation remain unverified. |
| Potential native limitation, 2 reports | The Library sidebar row was near the contrast threshold while it had the system's inactive selection styling. Check both focus states before attributing the finding to the app. |
| Invalid test condition, 4 contrast reports and 2 geometry failures | The failed title-bar drag left Settings over the Library heading and description in both appearances. The contrast of the Library text in isolation remains unknown. |

### Revised test design

The test closes Settings for the Library audits and minimizes the Library for the Settings audits. It checks the window state before auditing each scene in Light and Dark. All audit categories and findings are retained, along with the launch, keyboard shortcut, label, and picker assertions. The revised sequence has not run in a graphical session.

## Remaining manual accessibility checks

- [ ] **VoiceOver, Light and Dark.** Navigate both Library panes, read the empty state, announce and activate the Appearance picker, and confirm focus returns when Settings closes.
- [ ] **Keyboard only.** With Full Keyboard Access, toggle the sidebar, open Settings, focus the picker, and choose System, Light and Dark. Check the focus indicator. [Apple's accessibility settings guide](https://support.apple.com/guide/mac-help/change-accessibility-settings-mchlp1400/mac)
- [ ] **Contrast and typography.** At 13-inch laptop size in both appearances, inspect the unobscured empty state, the selected sidebar row with the Library active and inactive, and Settings text. Increase accessibility text size and check for scaling, clipping, and unreachable controls. [Apple's guidance on enlarging text](https://support.apple.com/guide/mac-help/accessibility-features-for-vision-mchl67c83f41/mac)
- [ ] **macOS 15 runtime.** On Apple Silicon, record the exact 15.x version and repeat the checks. The earlier runtime evidence is from macOS 27.0.1.

**Review assignment.** Revisit UI audits, keyboard, VoiceOver, and contrast in M01-08. Verify typography and macOS 15 runtime behavior during the 0.5 accessibility and release review. Record the evidence in [issue #11](https://github.com/highoncodeine/specs/issues/11).

| Requirement | Evidence and remaining scope |
| --- | --- |
| FR-018 | The shell needs no account, network entitlement or provider. Study workflows are outside this task. |
| NFR-005 | Open. Isolated audit results, VoiceOver, keyboard-only picker operation, larger text, and macOS 15 runtime behavior are pending. |
| NFR-006 | SpecsCore imports no UI frameworks. The shared scheme and local package reference are tracked without signing credentials or user state. Provider work is deferred. |
| NFR-007 | Core tests run locally without paid services. macOS CI stays inactive until M01-08. |
