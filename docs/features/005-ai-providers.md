# AI providers

Requirements: FR-010 FR-011 FR-012 FR-013 NFR-001 NFR-002 NFR-007

## Scope
Cloud and local provider adapters, Keychain, capabilities, consent, grounded schema validation.

## Acceptance criteria
- Fake adapter exercises success, malformed schema, unknown source, timeout, rate limit, cancel.
- no automatic cloud fallback.
- cloud transmission requires consent.
- Keychain not DB.
- source-only unsupported claims flagged/rejected.
- enhanced supplemental labels.
- Validate provider behavior with deterministic fixtures. Live provider checks require explicit authorization.
