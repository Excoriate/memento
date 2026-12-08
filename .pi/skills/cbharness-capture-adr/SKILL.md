---
name: cbharness-capture-adr
description: Record a Memento design choice when reversing it would change compatibility, recovery, privacy or distribution.
---
<!-- Centralized skill: .ai/harness/skills/cbharness-capture-adr.md -->
<!-- Canonical payload SHA-256: sha256:3ed05ed368c5b9a7baf82c861932ad4a15088b4534082642194267e407360098 -->
<!-- Canonical payload begins -->
---
name: cbharness-capture-adr
description: Record a Memento design choice when reversing it would change compatibility, recovery, privacy or distribution.
---

# Record a design decision

Read related records under `.ai/harness/adrs` and check the implementation
and tests. Keep routine bug fixes in their regression tests. For a lasting
choice, create the next unused four-digit Markdown filename with a short slug.
Check for concurrent numbering before merging.

State the decision and its status. Distinguish a proposal from behavior already
in the product. Describe the failure that motivated the choice, the alternative,
the cost users or maintainers bear and the evidence that would justify revisiting
it. Link the implementation and a test or manual check. Omit private examples.

When a decision changes, link the successor from the earlier record and preserve
the historical rationale. Add the new record to `.ai/harness/context/routes.md`
as a decision. Refresh and check the editor copies as described in `AGENTS.md`.
