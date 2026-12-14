# Design system

Native Apple productivity, not a web dashboard. Use SwiftUI NavigationSplitView, system sidebar/list rows, toolbar, native sheets, context menus, menu bar and Settings scene. AppKit only where the native SwiftUI interaction is inadequate. Primary view is library or reviewer, never a decorative statistics dashboard.

Sidebar: Recents, Reviewers, Flashcards, Templates, nested folders. Content: source list/preview, reviewer, or deck. Inspector: optional source details/configuration, hidden by default. One prominent Create action; drag/drop surface should be obvious but not permanently huge. Use system color, accent, SF Symbols, system typography, dynamic accessibility sizes, restrained separators, no gradients or decorative card grids. Use semantic colors, not hardcoded light backgrounds.

Reviewer: comfortable reading measure, clear heading hierarchy, contextual block insertion via slash menu, subtle block handles on focus/hover, source references adjacent to content, native undo/redo, selection across text/blocks where supported. Generation setup uses presets with progressive disclosure (coverage, sections, engine, additional instructions). Show explicit cloud destination and data-sharing confirmation. Show progress/cancel inline or in a sheet; keep original edits safe.

Required states: empty, importing, ready, warning, failed, offline, generation cancelled, partial output, missing reference, no search results. Every interactive control has an accessible label, keyboard focus, and actionable behavior. No fake controls. Verify the experience at 13-inch laptop size, in Light and Dark, and by keyboard at the relevant milestone or release review. Follow the [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/).
