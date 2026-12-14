# Testing strategy

Deliver the functional change first. Run one targeted build for changes to build inputs and essential tests for changed business logic. Reuse relevant passing results and keep existing tests and repository CI checks.

Run automated UI tests, accessibility audits, VoiceOver, typography, and older macOS runtime checks at the pre-release refinement review (Milestone 0.5). Record deferred work and its tracker in the task evidence. Avoid screenshots, routine GUI automation, repeated builds and audits, and verbose output.

- Unit: folder cycles, path safety, normalization, parser limits, stable source IDs, deterministic extraction, template assembly, scheduling, export quoting, migrations.
- Integration: temporary SQLite and managed directory, interrupted imports, duplicate handling, reference invalidation, backup/restore, provider mocks (timeouts, malformed schema, rate limits, cancellation, retry), no-network standard path.
- UI: launch, folder creation, import, generation, editor undo/redo, reopen, export and study; keyboard/VoiceOver and light/dark manual checks. Use synthetic data only.
- Golden fixtures: simple text PDF, digital PPTX/DOCX, repeated headers, ambiguous definitions, image-only slide, invalid ZIP, dense formulas; expected extract text and locator map. Build small fixtures legally; no copied private lecture files.
- CI: deterministic tests, no secrets or network-dependent inference. Run live models only manually with explicit authorization, synthetic inputs and spending limits. Validate quality rubric in AI_GENERATION.md. Record hardware, model version, context and timing.
- Performance targets from REQUIREMENTS.md; record p95 search and UI responsiveness on M2/16GB. Report actual tests, skipped tests and blockers in PR. Release gate includes cold launch, backup/restore, data migration, export verification, no secret leakage and signed/notarized artifact verification when distributed as trusted build.

Repository CI runs `python3 scripts/check_repo.py`, the Python repository tests, and Conventional Commit title validation. Check the staged diff for whitespace locally. Use actionlint for workflow changes and ShellCheck for shell script changes. Confirm the required checks on the PR head.
