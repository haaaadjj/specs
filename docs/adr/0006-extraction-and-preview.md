# ADR 0006 — Extraction and preview feasibility

Accepted for M01-07 on 2026-12-14. Scope covers FR-003, FR-004, FR-009, NFR-002, and NFR-003 at feasibility level.

## Decision

Use PDFKit for digital PDF text and page navigation, strict UTF-8 decoding for plain text and Markdown, and ZIPFoundation with Foundation XMLParser for Open XML. Read ZIP entries as bounded byte streams. Do not unpack them to filesystem paths. The spike pinned ZIPFoundation 0.9.21, an MIT release published 2026-11-21 with fixes for malformed archives and symlink containment. The app does not link the spike package. A system libarchive stub is present on the tested SDK, but its public C headers are absent. Relying on a shell archive tool or maintaining a ZIP decoder would broaden the import boundary. PDFKit, Foundation, and Quick Look are supplied by macOS. [ZIPFoundation license](https://github.com/weichsel/ZIPFoundation/blob/0.9.21/LICENSE) · [ZIPFoundation release](https://github.com/weichsel/ZIPFoundation/releases/tag/0.9.21) · [PDFKit](https://developer.apple.com/documentation/pdfkit) · [Quick Look thumbnails](https://developer.apple.com/documentation/quicklookthumbnailing/qlthumbnailgenerator)

Pair each locator with its source UUID and extraction revision. PDF locators use the one-based physical page index. PPTX uses manifest order with the internal slide part retained. DOCX uses the paragraph ordinal in document order, with empty slots retained for offsets. Plain text and Markdown use the source-snapshot section ordinal. Preserve Markdown source text. Replacement creates a new revision, so old references can retain their locator or show a stale state.

PDFView navigates directly to a PDF page. For PPTX use a whole-document preview where Quick Look supports it, with the extracted slide number and text shown separately. If no preview is available, offer to open the original in the user's chosen application. The spike found no evidence for exact Quick Look slide navigation.

## Evidence

Copy `scripts/spikes/extraction` to a temporary directory. Run `python3 fixtures.py <new-fixture-directory>` from the copied package, then `swift run ExtractionSpike <fixture-directory>`. The synthetic checks passed on Xcode 27.2 and macOS 27.0.1 for digital PDF text, PDF page jump, image-only PDF with no searchable text, ordered PPTX and DOCX, Unicode TXT and Markdown, malformed and truncated ZIP, oversized source, expanded archive rejection, DTD rejection, and cancellation before a read. Quick Look returned a PDF thumbnail and returned `QLThumbnailErrorDomain 0` for the minimal synthetic PPTX. Preview availability for other PPTX files was unverified.

The spike bounds source bytes to 64 KiB, ZIP entries to 64, and aggregate declared expansion to 64 KiB. It also bounds bytes delivered by each extraction callback. Those are fixture limits. Production must define separate file, page/section, archive count, expansion, XML depth, and extracted text budgets. Do not follow external relationships or resolve external XML entities. Reject DTDs and validate internal part references. Apply cancellation to copy/read and decompression chunks and between pages or parts. PDFKit calls themselves have no demonstrated mid-call cancellation point.

## Remaining 0.2 work

Implement the extraction adapters and status mapping, index the resulting segments, verify locator persistence and the user-facing preview fallback, and test more representative Office files. Image-only PDFs and embedded images require a visible unsupported-content warning. Equation objects, OCR and complex layout remain beyond this spike.
