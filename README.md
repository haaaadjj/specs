# specs

A native, local-first study workspace for students. Turn lecture materials into customizable reviewers and flashcards, with or without generative AI.

**Status:** M01-01 native macOS shell in development. Library navigation and appearance Settings are implemented; adding materials is not yet available. No installer or release is published.

## Planned capabilities

- Organize PDF, PPTX, DOCX and text files in nested folders.
- Generate source-grounded reviewers with configurable coverage, templates and a native block editor.
- Use offline extractive generation, local models or optional cloud providers.
- Study flashcards offline and export reviewers (PDF/Markdown) or decks (CSV/TSV).

macOS first; iOS/iPadOS later. No account, mandatory backend, workspace sharing or in-app GitHub integration.

## Development

Read [AGENTS.md](AGENTS.md), [product](docs/PRODUCT.md), [architecture](docs/ARCHITECTURE.md), and [roadmap](docs/ROADMAP.md). Start with [bootstrap](docs/BOOTSTRAP.md). Open `App/macOS/specs.xcodeproj` and select the shared `specs` scheme. See bootstrap for the verified toolchain, build commands and compatibility limits.

Stage reviewed files, then run `python3 scripts/check_repo.py` and `python3 -m unittest discover -s scripts/tests` to validate the starter. See [contributing](CONTRIBUTING.md) for branches and commits. See [GitHub setup](docs/GITHUB.md) for required repository settings and [initialization record](docs/INITIALIZATION.md) for validation and pending gates.

## License

The free core is licensed under the [MIT License](LICENSE). Copyright (c) 2026 highoncodeine. Optional paid functionality is outside this release scope.
