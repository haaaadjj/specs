# Document processing

Requirements: FR-003 FR-004 FR-005 FR-009

## Scope
Extract page/slide/section text and locators; bounded parsing; expose image-only and formula limitations.

## Acceptance criteria
- Synthetic PDF/PPTX/DOCX/TXT/MD produce expected segments in order.
- corrupt or oversized input fails safely.
- image-only source warns.
- references survive relaunch.
- selected ranges exclude other text.
- exact slide navigation tested or fallback disclosed.
