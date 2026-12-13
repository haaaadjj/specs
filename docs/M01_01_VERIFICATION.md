# M01-01 verification

[Issue #1](https://github.com/highoncodeine/specs/issues/1) remains open. See [Bootstrap](BOOTSTRAP.md) for toolchain and reproduction steps.

## Evidence from December 10, 2026

- Local package resolution, a clean unsigned Debug build and all three SpecsCore tests passed. The tests include fallback for unknown or missing appearance preferences.
- XCTest launched the app, found the empty Library, toggled the sidebar with the keyboard and opened Settings with Command-Comma. It found the Appearance label.
- The last UI run failed both tests. Menu type-ahead left System selected instead of Light and the audit flagged contrast in the empty state. An earlier audit also reported missing descriptions.

## December 13 follow-up

A clean unsigned arm64 Debug build passed on Xcode 27.2 and macOS 27.0.1. The first focused runtime test verified launch, the Library empty state, the sidebar keyboard shortcut, Command-Comma, the Appearance label, and Light selection. The Light audit stopped on an unlabeled native window content group.

The window content labels now attach to the native content views. The earlier SwiftUI labels described groups inside those views. One focused XCTest run rebuilt the app and verified launch, the sidebar shortcut, Command-Comma, and the picker values Light, Dark and System. The full audits ran in both appearances and showed **Appearance settings** and **Library workspace** on the native groups.

### Baseline audit findings

The two appearances produced 13 findings after the native window labels were added.

| Count | Affected element | Source and evidence |
| --- | --- | --- |
| 4 | Library sidebar and detail groups, in Light and Dark | The unlabeled groups are direct children of the native SwiftUI `NavigationSplitView` split group. The Sidebar outline and the empty-state text are exposed inside those groups. |
| 2 | Appearance picker, in Light and Dark | XCTest reported a missing accessibility action on the native pop-up button. The picker exposed its label and value, and mouse selection worked. VoiceOver activation remains a separate check. |
| 4 | Empty Library heading and description, in Light and Dark | The recorded Settings window frame overlaps both text elements. The contrast readings were taken with part of the Library obscured. |
| 2 | Selected Library sidebar row, in Light and Dark | The audit reported near-threshold contrast on the native selection in the inactive Library window. The row uses system colors. |
| 1 | “System follows the appearance selected in macOS,” in Light | The app applied secondary foreground styling to this explanatory text. |

### Consolidated correction and focused validation

The SwiftUI picker uses its standard menu style, and Settings explanatory text uses the default foreground. The test attempts a title-bar drag when Settings covers the empty-state text, verifies the window geometry in each appearance, and still runs all audit categories if the geometry check fails.

One XCTest on Xcode 27.2 and macOS 27.0.1 reached both appearances and verified Light, Dark and System picker values. It failed with 12 audit findings and two geometry assertion failures. The Settings explanation contrast warning cleared.

| Count | Remaining finding | Cause indicated by the run |
| --- | --- | --- |
| 4 | “Element has no description” on the Library sidebar and detail pane groups | The direct children of the native split group still have empty labels in both appearances. |
| 2 | “Action is missing” on the Appearance pop-up button | XCTest still reports a missing accessibility action with SwiftUI's standard menu style in both appearances. The button retains its name and value and opens by click. VoiceOver activation remains unverified. |
| 2 | “Contrast nearly passed” on the selected Library sidebar row | The row is rendered with the native inactive selection while Settings has focus. No application foreground or background color is applied to the row. |
| 4 | “Contrast failed” on “Your library is empty” and its description | Settings remained over the text in both appearances. The app audit cannot establish the contrast of these elements when they are unobscured. |
| 2 | “Settings obscures Library text” | The title-bar drag did not move the Settings window clear of the text. Both geometry assertions recorded the overlap. |

The PR remains a draft. No audit findings were suppressed.

## Remaining manual accessibility checks

- **VoiceOver in Light and Dark.** Navigate between the Library sidebar and detail, read the empty state, and open Settings. Confirm the regions have meaningful labels, the picker announces its current value and supports activation, and focus returns predictably when Settings closes.
- **Keyboard-only picker operation.** With Full Keyboard Access enabled, reach the picker by keyboard, select System, Light and Dark using the native menu, and confirm the selection and focus indicator. [Apple's accessibility settings guide](https://support.apple.com/guide/mac-help/change-accessibility-settings-mchlp1400/mac)
- **Scaled typography.** At 13-inch laptop size, try larger macOS accessibility text settings in Light and Dark. Record whether Library and Settings text scales, wraps without clipping, and leaves controls reachable at the smallest usable window size. [Apple's guidance on enlarging text](https://support.apple.com/guide/mac-help/accessibility-features-for-vision-mchl67c83f41/mac)
- **Unobscured contrast and native selection.** With Settings closed or clear of the Library, check the empty-state heading and description in Light and Dark. Check the selected sidebar row with the Library active and inactive.
- **macOS 15 compatibility.** Launch on an Apple Silicon Mac running macOS 15 and repeat the keyboard, VoiceOver, appearance and larger-text checks. Record the exact OS version and results. The deployment target is 15.0. The verified host ran macOS 27.0.1.

| Requirement | Evidence and remaining scope |
| --- | --- |
| FR-018 | The shell needs no account, network entitlement or provider. Study workflows are outside this task. |
| NFR-005 | Open. Resolve the remaining audit findings and complete the manual checks above. |
| NFR-006 | SpecsCore imports no UI frameworks. The shared scheme and local package reference are tracked without signing credentials or user state. Provider work is deferred. |
| NFR-007 | Core tests run locally without paid services. macOS CI stays inactive until M01-08. |
