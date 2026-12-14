# specs

A native, local-first study workspace for students. Turn lecture materials into customizable reviewers and flashcards, with or without generative AI.

**Status:** The M01-01 native macOS shell has functional Library navigation and appearance Settings. Adding materials and distribution are later milestones.

## Planned capabilities

- Organize PDF, PPTX, DOCX and text files in nested folders.
- Generate source-grounded reviewers with configurable coverage, templates and a native block editor.
- Use offline extractive generation, local models or optional cloud providers.
- Study flashcards offline and export reviewers (PDF/Markdown) or decks (CSV/TSV).

macOS first; iOS/iPadOS later. No account, mandatory backend, workspace sharing or in-app GitHub integration.

## Development

Read [AGENTS.md](AGENTS.md), [product](docs/PRODUCT.md), [architecture](docs/ARCHITECTURE.md), and [roadmap](docs/ROADMAP.md). Start with [bootstrap](docs/BOOTSTRAP.md). Open `App/macOS/specs.xcodeproj` and select the shared `specs` scheme. See bootstrap for the verified toolchain, build commands and compatibility limits.

Use the [testing strategy](docs/TESTING.md) to choose targeted local checks. See [contributing](CONTRIBUTING.md) for branches and commits, and [GitHub setup](docs/GITHUB.md) for repository CI.

## License

The free core is licensed under the [MIT License](LICENSE). Copyright (c) 2026 highoncodeine. Optional paid functionality is outside this release scope.
