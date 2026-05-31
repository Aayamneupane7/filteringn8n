# ADR-001: n8n as Orchestration Layer, Not Business Logic Container

**Status:** Accepted  
**Date:** 2026-05-26

## Context

We needed to decide how much logic to put inside n8n workflows vs. a separate service.

Options considered:
1. **All-in-n8n** — state machine, scoring, Groq calls, all in n8n nodes/Code blocks
2. **Thin n8n + custom service** — n8n handles webhooks/scheduling/notifications only; all logic in separate service
3. **No n8n** — pure custom backend

## Decision

**Option 2: Thin n8n + Lead Qualification Service.**

n8n scope: webhook receipt, message sending, cron scheduling, counsellor notification.  
LQS scope: conversation state, scoring, response parsing, Groq calls.

## Rationale

- n8n Code nodes become unmaintainable for complex state machines — no version control, no tests, no type safety
- Business logic in n8n is opaque: hard to test, hard to debug, hard to hand off
- n8n excels at integration glue — HTTP calls, scheduling, notifications — which is all we need from it
- Custom service can be unit-tested, version-controlled, deployed independently
- Groq API key management cleaner in service env vars than n8n credentials store

## Consequences

- Two services to deploy instead of one — minor ops overhead (mitigated by Docker Compose)
- n8n execution logs provide workflow-level trace; LQS logs provide business-logic trace — two places to look for full trace (acceptable)
- LQS must be on same Docker network as n8n for internal HTTP calls
