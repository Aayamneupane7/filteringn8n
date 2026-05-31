# ADR-003: Groq Used Only for NLU Field Extraction

**Status:** Accepted  
**Date:** 2026-05-26

## Context

The conversation flow has a mix of structured inputs (numbered options) and free-text inputs (course name, field of study, English score, college name). We needed to decide Groq's role.

Options:
1. **Groq drives conversation** — generates each question, interprets all responses, decides flow
2. **Groq extracts fields only** — called only when free-text normalization is needed; everything else is deterministic
3. **No Groq** — all inputs forced to numbered options

## Decision

**Option 2: Groq for NLU extraction only.**

Groq is called for exactly 4 field types:
- Course name (Q1)
- Field of study (Q8)
- English test score (free-text follow-up)
- College/university name (Q11 follow-up)

All other inputs (numbered options, yes/no, year) parsed deterministically.

## Rationale

- Option 1 creates a brittle system: prompt changes alter behavior unpredictably; hallucinations at any step can corrupt state
- Option 3 degrades UX — users expect to type "nursing" not "1 for Nursing"
- Option 2 minimizes AI surface area to lowest-risk use case (structured extraction, not decision-making)
- Groq failure in Option 2 is recoverable: default to `OTHER`, continue flow — no conversation break

## Consequences

- Groq API calls: maximum 4 per complete lead qualification (~0.004 API calls/msg average)
- Groq prompt is tightly constrained: `temperature=0`, max_tokens=50, closed-set outputs
- LQS must handle Groq timeout/error gracefully without blocking conversation
- If a user types a very unusual course name, it maps to `OTHER` — accepted limitation
