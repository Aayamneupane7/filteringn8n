# Lead Qualification Service (LQS)

## Purpose

Stateless HTTP service. Owns all business logic. Called by n8n.

**Stack:** Node.js (Express or Fastify)  
**Port:** 3000 (internal Docker network only — not publicly exposed)

---

## API Endpoints

### `POST /process-message`

Called by n8n `wa-inbound` workflow on every inbound WhatsApp message.

**Request:**
```json
{
  "wa_id": "+61412345678",
  "display_name": "Jane Smith",
  "message_id": "wamid.abc123",
  "message_type": "text",
  "content": "1",
  "timestamp": "2024-01-15T10:30:00Z"
}
```

**Processing flow:**
1. Deduplicate: check `messages.wa_message_id` — return 200 if already processed
2. Upsert lead by `wa_id`
3. Load active conversation state
4. Log inbound message to `messages`
5. Parse response for current question
6. Update lead fields
7. Recalculate score
8. Advance state machine
9. Determine next action (next question / score / escalate)
10. Call n8n `wa-send-message` webhook with next message
11. Log `scoring_events`

**Response:** `{ ok: true }`

---

### `GET /lead-summary/:lead_id`

Returns formatted lead data for counsellor handover. Called by n8n escalation workflow.

**Response:**
```json
{
  "lead_id": "uuid",
  "wa_id": "+61412345678",
  "display_name": "Jane Smith",
  "score": 85,
  "status": "HOT",
  "course": "NURSING",
  "study_level": "BACHELOR",
  "preferred_city": "MELBOURNE",
  "timeline": "WITHIN_6M",
  "english_test": "IELTS",
  "english_score": 6.5,
  "financial_ready": "FULL",
  "qualification": "BACHELOR",
  "field_of_study": "SCIENCE",
  "grad_year": 2022,
  "gpa": "3.5",
  "preferred_college": "RMIT University",
  "score_breakdown": {
    "intent": 20,
    "timeline": 20,
    "english": 15,
    "financial": 20,
    "course": 10,
    "completion": 10,
    "response_time": 5
  }
}
```

---

### `GET /health`

Returns `{ status: "ok", db: "ok" }` — used by Docker health checks.

---

## Conversation State Machine

Each `processMessage` call:
1. Loads `conversations.state`
2. Routes to state handler
3. State handler parses input, updates DB, returns next state + next message

### State Handlers

| State | Input Expected | On Valid | On Invalid |
|-------|---------------|----------|-----------|
| `INIT` | (any — auto-advance) | Send opening, → `OPENING_SENT` | — |
| `OPENING_SENT` | (any message) | Send Stage 2 question, → `INTENT_FILTER` | — |
| `INTENT_FILTER` | `1`, `2`, or `3` | Set intent, → `STUDY_GOAL` | Re-ask with clarification |
| `STUDY_GOAL` | Q1 (text), Q2 (1/2/3), Q3 (1-6/none) | Set course/level/city, → `TIMELINE` | Re-ask |
| `TIMELINE` | `1`, `2`, or `3` | Set timeline, → `ENGLISH_READINESS` | Re-ask |
| `ENGLISH_READINESS` | `1`, `2`, or `4` | Set english_test; if 1/2 → ask score, → `FINANCIAL` | Re-ask |
| `FINANCIAL` | `1`, `2`, or `3` | Set financial_ready, → `ACADEMIC_PROFILE` | Re-ask |
| `ACADEMIC_PROFILE` | Q7(1-4), Q8(text), Q9(year), Q10(gpa) | Set academic fields, → `COLLEGE_PREF` | Re-ask |
| `COLLEGE_PREF` | `1` or `2`; if 1 → follow-up text | Set college, → `SCORING_COMPLETE` | Re-ask |
| `SCORING_COMPLETE` | — | Calculate final score, trigger escalation | — |

**Multi-question stages (STUDY_GOAL, ACADEMIC_PROFILE):** Track sub-question via `conversations.current_question`. Ask one question at a time.

---

## Scoring Module

Pure function. No side effects. No AI.

```
score(lead) → integer 0-100

rules:
  if lead.intent === 'SERIOUS'    → +20
  if lead.timeline === 'WITHIN_6M' → +20
  if lead.english_test in ['IELTS','PTE'] → +15
  if lead.financial_ready === 'FULL' → +20
  if lead.course is recognized     → +10
  if conversation.state reached COLLEGE_PREF → +10
  if avg_response_time < 5min      → +5
```

Called after every field update. Score stored in `leads.score` and breakdown in `leads.score_*` columns.

---

## Groq Integration

Called only for free-text normalization. Never for decision-making.

### When Called

| Trigger | Input | Expected Output |
|---------|-------|----------------|
| Q1 response | Raw course text | `{ course: "NURSING" \| "IT" \| "ECE" \| "MBA" \| "COOKERY" \| "ENGINEERING" \| "MCA" \| "MASTER" \| "OTHER", recognized: bool }` |
| Q8 response | Raw field of study | `{ field: "MANAGEMENT" \| "SCIENCE" \| "IT" \| "EDUCATION" \| "ENGINEERING" \| "MCA" \| "OTHER" }` |
| English score follow-up | Raw score text | `{ score: 6.5 }` (numeric only) |
| Q11 follow-up | College name text | `{ college: "<normalized name>" }` |

### Groq Prompt Pattern (tight, deterministic)

```
Extract the [field] from this text. Return ONLY valid JSON, no explanation.
Valid values: [list]
If unclear or not in list, return { "recognized": false }.
Text: "[user input]"
```

Model: `compound-beta-mini` or `llama-3.1-8b-instant`  
Temperature: 0 (deterministic)  
Max tokens: 50

### Failure Handling

If Groq returns error or unparseable JSON:
- Log `GROQ_ERROR` event
- Set field to `OTHER` / `UNRECOGNIZED`
- Continue flow — never block conversation on Groq failure

---

## Response Parser

For numbered options (most questions): exact string match on `1`, `2`, `3`, etc.  
Trim whitespace. Case-insensitive for text.  
Re-prompt if option number out of range.

---

## Environment Variables

```
DATABASE_URL=postgresql://user:pass@postgres:5432/leaddb
N8N_SEND_MESSAGE_WEBHOOK=http://n8n:5678/webhook/send-message
N8N_ESCALATE_WEBHOOK=http://n8n:5678/webhook/escalate-lead
GROQ_API_KEY=<from env, never hardcoded>
LOG_LEVEL=info
```

---

## Logging

Structured JSON to stdout. Fields: `timestamp`, `level`, `event`, `lead_id`, `wa_id`, `state`, `duration_ms`.

Docker Compose captures stdout. Ship to log aggregator if needed (Loki, Papertrail, etc.).
