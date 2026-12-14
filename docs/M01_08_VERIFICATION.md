# M01-08 acceptance

Status on 2026-12-14: **complete under the revised compilation and deterministic test gate**. Issues 2–7 are closed and their project items are Done. [Issue #8](https://github.com/highoncodeine/specs/issues/8) and the [deferred shell review](https://github.com/highoncodeine/specs/issues/11) remain open.

## Clean-checkout results

- Xcode 27.2 (27B52) on arm64 macOS 27.0.1 resolved the tracked dependencies and built the app unsigned. All 15 deterministic tests passed, including folder validation and recovery, import cancellation, interruption and restart recovery, and queue retry.
- The isolated XCTest launched the Library against a UUID-scoped test store, found the initial empty state, toggled the sidebar by keyboard, opened Settings, and selected Light and Dark. The owner confirmed VoiceOver for the folder and offline import paths separately in M01-03 and M01-05.
- XCTest reported 14 accessibility findings and one window-restoration failure. With Settings closed, the Light Library audit found unnamed split-view groups and a contrast failure on the empty-state heading. While auditing Settings, XCTest reported a missing action for the Appearance pop-up in both modes and also included minimized Library elements in its scan. Contrast findings from those minimized elements are inconclusive. The Window menu did not offer the expected Library item, so the sequence stopped before the unobscured Dark Library audit.

## CI status

The owner approved moving exhaustive UI and accessibility verification to Milestone 0.5. Issue #11 tracks the unresolved findings and window-restoration failure. NFR-005 remains open. No additional local build or UI run was performed.

The macOS workflow selects GitHub’s arm64 `xcode-27` image and verifies exact build `27B52`. It runs compilation and deterministic tests. The existing UI test is available with `scripts/test-macos.sh --ui` for pre-release refinement. The release template remains inactive. [GitHub runner documentation](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)

PR #18 passed all three GitHub checks and merged as `6e89ab0`. Milestone 0.1 is closed and the macOS check is required on main. [PR #18](https://github.com/highoncodeine/specs/pull/18)
