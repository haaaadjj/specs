# Testing strategy

Run essential tests for changed functionality and one targeted build when necessary. Reuse successful results while relevant code is unchanged. Keep useful existing tests and required GitHub CI. Cover data integrity, security, persistence, and critical logic first, including failure, cancellation, or recovery where relevant. Use synthetic fixtures and deterministic providers. CI uses no paid endpoints or secrets.

Defer comprehensive regression, accessibility, typography, performance, and older macOS runtime verification to pre-release refinement. Material risk warrants focused additional verification. VoiceOver, GUI automation, manual accessibility requests, and screenshots require an explicit request. See [Issue #11](https://github.com/highoncodeine/specs/issues/11) for open accessibility evidence.

Inspect the diff and report observed results. Required checks are repository validation, Conventional Commit title validation, and the pinned macOS build and deterministic tests.
