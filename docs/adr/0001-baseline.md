# ADR 0001 — Platform and architecture baseline

Status: baseline accepted by owner on 2026-12-10; storage/editor/parser choices remain subject to the ADR 0002 evidence gates. Date: 2026-12-10.

Context: macOS-first, later iOS, fully local, block editor, optional models and clean native UX. Alternatives: web app, Tauri, native Swift; SwiftData vs SQLite/GRDB; custom editor vs TextKit.

Accepted direction: SwiftUI/AppKit with shared Swift core; SQLite/GRDB subject to spike; macOS 15+ Apple Silicon, build on Xcode 26-compatible toolchain; optional on-device API runtime gated; native TextKit spike before editor commitment. MIT approved by the owner for the open-source core; copyright (c) 2026 highoncodeine. Avoid backend and plugin framework. Consequences: stronger native integration, platform-specific UI work, parser/editor complexity, signing cost and migration responsibility. Record separate ADR if spike changes baseline.
