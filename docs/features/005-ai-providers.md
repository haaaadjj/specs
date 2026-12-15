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

## Provider workflow

Standard remains offline. In Settings → Providers, connect ChatGPT or OpenRouter in the system browser, or create a Gemini key in [Google AI Studio](https://aistudio.google.com/apikey). OpenAI API keys and custom HTTPS endpoints are under Advanced. Studio lists connected accounts and their models. Local discovery checks Ollama and LM Studio on loopback only. Local servers can relay requests, so verify their configuration before sending private data.

[ChatGPT plan access](https://developers.openai.com/siwc/token-sharing-open-source) and [OpenRouter](https://openrouter.ai/docs/guides/overview/auth/oauth) use PKCE and a temporary loopback listener for the browser callback. ChatGPT disconnect revokes the renewable session. OpenRouter disconnect removes the local key. Revoke it in OpenRouter to invalidate it remotely.

Studio and section regeneration require a new preview and authorization for every model job. The selected text (up to 48,000 UTF-8 bytes and 512 nonempty segments) is sent with temporary IDs and settings once per requested section. Narrow the range for smaller model contexts. Source-only accepts exact excerpts and uses local prompts for questions. Enhanced additions carry a Supplemental label. Check original context before relying on an excerpt.
