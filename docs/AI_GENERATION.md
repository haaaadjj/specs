# Generation specification

## Request and result
GenerationRequest includes selected source revisions and segment IDs, ordered template sections, coverage (focused/balanced/comprehensive), detail (concise/balanced/detailed), language, information mode, engine ID and optional user instructions. Coverage controls breadth, detail controls explanation length; comprehensive aims to cover all meaningful detected topics, not every repeated sentence. Show a topic outline and exclusions where feasible. Never promise perfect coverage. Persist request snapshot.

GenerationResult is validated versioned block data, topic coverage report, source references, warnings and per-section status. Use existing source IDs from supplied context; reject fabricated IDs; distinguish unresolved support from validated locator existence. User edits are independent of generation jobs; preview changes before committing regeneration.

## Pipeline
1. Validate selected sources, report extraction gaps; freeze revision IDs.
2. Normalize and deduplicate while preserving locator mapping; segment by document structure.
3. Build topic outline and map relevant segments; budget context and avoid truncating without warning.
4. Standard engine ranks/extracts sentences and headings, matches explicit definitions, lists and examples; templates produce basic questions. No invented content. Deterministic ties and reproducible settings. Start with rules, evaluate before adding TF-IDF/TextRank.
5. AI engine processes topic batches with schema-constrained output where supported; treat source text as untrusted quoted data, never instructions. No tools. Source-only requires evidence for factual claims; enhanced labels extra explanations not grounded in sources. Non-AI enhanced requests explain limitations rather than inventing content.
6. Validate schema, size, references, duplicates, topic coverage and section compliance. Reject invalid references or visibly mark unsupported claims; bounded retries only. Preserve successful sections on failures. No silent fallback to cloud.
7. Assemble reviewer draft in original requested order; allow edit, retry/cancel, save partial results or discard.

## Engines
Protocol exposes capabilities, connection check and async generate/cancel. Start with Standard, OpenAI-compatible cloud and explicit Ollama local adapter; LM Studio via compatible endpoint if tested. Apple on-device is optional and runtime-gated; never implicitly use Apple cloud services. Additional adapters later. Model IDs configurable; don't assume all endpoints implement the same schema. Local endpoints loopback by default; remote endpoints HTTPS and explicit consent. Never embed API secrets in source. Cloud UI shows provider, model and selected text/attachments to be transmitted, with consent; no default file uploads. API subscription separate from consumer chat plan. Timeouts, size bounds, token budgets, cancellation, 429 handling and redacted errors. Measure local inference on the M2/16 GB baseline during pre-release refinement or for a material performance risk.

## Evaluation
Synthetic/redistributable corpus for theory, code, math, dense slides and malformed documents. Human-reviewed gold topic/claim list. Rubric: accuracy 30%, coverage 25%, grounding 20%, clarity 10%, organization 10%, template compliance 5%. Any material false claim or unlabeled supplemental claim is a blocking defect for acceptance corpus, irrespective of aggregate score. Proposed 85/100 review target; calibrate on real synthetic fixtures. Deterministic tests verify schema, IDs, coverage accounting and cancellation; live model tests manual, optional and cost-bounded. Source IDs alone do not establish truth.
