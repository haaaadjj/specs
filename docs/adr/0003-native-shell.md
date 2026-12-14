# ADR 0003 — Native shell and shared preference boundary

Status: accepted within M01-01's approved scope. Date: 2026-12-10.

## Decision

Use one SwiftUI macOS app and one local Swift 6 package, SpecsCore. The initial app is Apple Silicon only with deployment target macOS 15.0. The project and shared `specs` scheme are tracked directly; no project generator or external dependency is required.

`SpecsApp` is the composition root. SwiftUI owns window/navigation state and `AppStorage` owns the single appearance preference. SpecsCore owns the platform-neutral, Sendable preference value and stable string representation. Unknown or missing values fall back to System without rewriting stored data until the user chooses a value. This is the shell's tested recovery invariant, not a library persistence implementation.

Use native `NavigationSplitView`, List, `ContentUnavailableView`, Settings, Form and Picker. Include only the Library destination while other destinations lack behavior. The empty state explicitly says adding materials is unavailable; there are no import, create, generation or search placeholders. Settings offers a functional System/Light/Dark choice, with semantic system colors and fonts throughout.

The app sandbox entitlement grants no network or file-access exceptions. There are no accounts, external calls, analytics, adapters, repositories or asynchronous jobs to construct at this stage. Cancellation tests become applicable when cancellable operations exist.

## Alternatives and consequences

An empty core package or a test-only arithmetic function would not establish a useful boundary. Sharing the preference value lets the actual app exercise the package while keeping SwiftUI and UserDefaults out of core. Persisting library records, adding a provider abstraction or introducing GRDB now would cross M01-02's gate.

A web shell, custom styling framework or external project generator adds dependencies without helping this slice. The native shell provides built-in menu commands and accessible controls. Native accessibility still requires runtime verification; labels alone do not establish a full VoiceOver audit.

No signing identity or team is stored. A clean unsigned build is required independently from any local ad-hoc signing needed to execute UI tests. Package resolution is the tracked local reference plus Package.swift; with zero remote dependencies Xcode does not generate Package.resolved. Do not invent an empty lockfile. Track the generated app lockfile when a reviewed external dependency is introduced.

Compatibility is limited to recorded host verification in BOOTSTRAP.md. A deployment target does not prove macOS 15 runtime support. Storage, editor, parsing, macOS CI activation and distribution retain their existing gates.
