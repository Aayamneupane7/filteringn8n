# ADR-002: Deterministic Scoring, Not AI-Judged Scoring

**Status:** Accepted  
**Date:** 2026-05-26

## Context

Lead scoring could be done two ways:
1. **AI judges score** — send full conversation to LLM, ask "what score 0-100?"
2. **Deterministic arithmetic** — pure function maps discrete field values to fixed point values

## Decision

**Deterministic arithmetic scoring.**

AI is used only for NLU field extraction (normalize free text → structured value). Once structured, scoring is pure math.

## Rationale

- AI-scored leads are not auditable — "why did this lead get 65?" has no traceable answer
- AI scoring introduces hallucination risk at the most critical decision point (escalation)
- Deterministic scoring is fully testable: `score({intent: 'SERIOUS', ...}) === 85` is provable
- Scoring rules match exactly what the client document specifies — no interpretation needed
- Score breakdown stored per-column in DB enables per-criterion reporting
- Changing a rule requires one line of code change, reviewed and version-controlled

## Consequences

- Groq cost is minimal (only for ~4 free-text normalizations per lead, not scoring)
- Score is fully explainable to counsellors
- Edge cases (partial answers, ambiguous options) handled by explicit defaults, not AI judgment
- Future rule changes require code deployment (not prompt editing) — acceptable given version control benefit
