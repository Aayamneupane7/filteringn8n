# System Architecture: WhatsApp Lead Qualification

## Context

**Client:** Alight Group — Australian education consultancy  
**Problem:** High volume of unqualified WhatsApp inbound leads drowning counsellors  
**Goal:** Auto-qualify via conversation, score leads, escalate only 70%+ scores to humans  
**Scale:** <500 msgs/day (low-traffic, single-server safe)  
**Infra:** Self-hosted n8n on VPS (DigitalOcean/Hetzner/Linode), Docker Compose  
**WhatsApp:** Meta Cloud API (webhooks)  
**AI:** Groq (compound-beta-mini or llama-3.1-8b-instant) via `GROQ_API_KEY` env var  
**DB:** PostgreSQL  
**CRM:** Not decided — integration hooks stubbed  

---

## Guiding Principles

1. **n8n = orchestration only** — routing, triggering, webhook handling. No business logic.
2. **Deterministic scoring** — score calculation is pure math, not AI judgment.
3. **AI = NLU extraction only** — extract structured fields from free text. Nothing more.
4. **Single source of truth** — PostgreSQL owns all lead state.
5. **Observable by default** — every state transition logged with timestamp + reason.

---

## High-Level Architecture

```
WhatsApp User
     │
     ▼
Meta Cloud API (webhook POST)
     │
     ▼
┌─────────────────────────────────────────────────────┐
│                 VPS (Docker Compose)                 │
│                                                     │
│  ┌──────────┐    ┌──────────────────────────────┐  │
│  │   n8n    │    │   Lead Qualification Service  │  │
│  │          │◄──►│   (custom Node.js/Python)     │  │
│  │ Webhook  │    │                              │  │
│  │ Router   │    │  - Conversation state mgmt   │  │
│  │ Notifier │    │  - Question flow controller  │  │
│  │ Scheduler│    │  - Deterministic scorer       │  │
│  └──────────┘    │  - Escalation decision       │  │
│                  └──────────┬─────────────────────┘  │
│                             │                        │
│              ┌──────────────▼──────────┐             │
│              │      PostgreSQL         │             │
│              │  - leads                │             │
│              │  - conversations        │             │
│              │  - messages             │             │
│              │  - scoring_events       │             │
│              └─────────────────────────┘             │
│                                                     │
│  ┌──────────────────────────────────────┐           │
│  │  Groq API (external)                 │           │
│  │  - NLU extraction only               │           │
│  │  - Called only for free-text fields  │           │
│  └──────────────────────────────────────┘           │
└─────────────────────────────────────────────────────┘
     │
     ▼
Meta Cloud API (send message)
     │
     ▼
WhatsApp User
```

---

## Component Responsibilities

### n8n (Orchestration Layer)

**Does:**
- Receive Meta webhook POST, verify signature, forward to Lead Qualification Service
- Send WhatsApp messages via Meta API (called by Lead Qualification Service via HTTP)
- Schedule follow-up reminders (2hr no-reply, 3-day warm nurture, weekly low-priority)
- Notify counsellors on hot lead escalation (email/Slack/WhatsApp message)
- Future: CRM sync webhook stubs

**Does NOT:**
- Store conversation state
- Make scoring decisions
- Parse user responses
- Run scoring logic

### Lead Qualification Service (Business Logic Layer)

Small stateless HTTP service (Node.js recommended — aligns with n8n ecosystem).

**Responsibilities:**
1. **Conversation State Machine** — tracks which stage each user is at
2. **Question Flow Controller** — serves correct next question based on state
3. **Response Parser** — maps numbered options to structured values; calls Groq only for free-text fields (Q1, Q8, English score, college name)
4. **Deterministic Scorer** — pure function: `score(lead) → number`
5. **Escalation Decider** — pure function: `decide(score) → HOT | WARM | LOW`
6. **Lead Summary Generator** — formats counsellor handover card

### PostgreSQL (State + Audit Layer)

Single source of truth. See [Database Schema](./database-schema.md).

### Groq (NLU Only)

Called **only** for free-text inputs where structured extraction is needed:
- Course name normalization (Q1: "nursing" → `NURSING`, "I want to do IT" → `IT`)
- Field of study normalization (Q8)
- English test score parsing ("got 6.5 in ielts" → `{test: "IELTS", score: 6.5}`)
- College name extraction (Q11 follow-up)

**Not** called for: numbered options, yes/no, dropdown selections.

---

## Conversation Flow State Machine

```
INIT
  └─► OPENING_SENT
        └─► INTENT_FILTER          ← Stage 2 (Q: serious/exploring/just checking)
              ├─► [no reply 2hr]   → REMINDER_SENT
              └─► STUDY_GOAL       ← Stage 3 (Q1: course, Q2: level, Q3: city)
                    └─► TIMELINE   ← Stage 4 (Q4: when to apply)
                          └─► ENGLISH_READINESS  ← Stage 5 (Q5: IELTS/PTE/none)
                                └─► FINANCIAL    ← Stage 6 (Q6: financial status)
                                      └─► ACADEMIC_PROFILE  ← Stage 7 (Q7-Q10)
                                            └─► COLLEGE_PREF  ← Stage 8 (Q11)
                                                  └─► SCORING_COMPLETE
                                                        ├─► ESCALATED_HOT
                                                        ├─► NURTURE_WARM
                                                        └─► NURTURE_LOW
```

Each state stored as enum in `conversations.state` column.

---

## Lead Scoring Logic

Deterministic. No AI. Pure arithmetic.

| Signal | Points | How Detected |
|--------|--------|--------------|
| Intent = "serious" (option 1) | +20 | Exact match on option number |
| Timeline = "within 6 months" (option 1) | +20 | Exact match |
| Has English test (IELTS or PTE) | +15 | Option 1 or 2 selected |
| Financial = "fully prepared" (option 1) | +20 | Exact match |
| Course specified (non-empty, recognized) | +10 | Groq normalization returned known field |
| All questions answered (state = COLLEGE_PREF done) | +10 | State machine complete |
| Response within 5 min avg | +5 | Calculated from message timestamps |

**Max score: 100**

### Escalation Rules

| Score | Classification | Action |
|-------|---------------|--------|
| 70–100 | HOT | Immediate escalation to counsellor |
| 40–69 | WARM | Add to 3-day nurture sequence |
| 0–39 | LOW | Add to weekly educational content sequence |

---

## Escalation Flow (HOT Lead)

1. Score calculated → 70+
2. Lead Qualification Service writes `status = HOT` to DB
3. Service calls n8n webhook: `POST /webhook/escalate-lead`
4. n8n workflow:
   a. Fetches full lead summary from DB via HTTP
   b. Sends counsellor WhatsApp message with formatted summary card
   c. Optionally: creates CRM record (stub webhook)
5. Service sends user confirmation message via n8n send-message webhook

---

## Follow-up / Nurture Scheduling

n8n scheduled workflows (cron-based):

| Trigger | Audience | Action |
|---------|----------|--------|
| 2hr after `OPENING_SENT` with no reply | No-reply users | Send reminder |
| 3 days after `NURTURE_WARM` set | Warm leads | Send nurture message |
| Weekly | All `NURTURE_LOW` | Send educational content |

n8n queries PostgreSQL directly (via n8n Postgres node) to find eligible leads.

---

## Security Architecture

- Meta webhook signature verified on every inbound request (HMAC-SHA256, `X-Hub-Signature-256`)
- Groq API key stored as `GROQ_API_KEY` env var — never in code or DB
- Meta credentials stored as `META_ACCESS_TOKEN`, `META_PHONE_NUMBER_ID` env vars
- PostgreSQL: no public exposure, internal Docker network only
- n8n: behind reverse proxy (Nginx/Caddy) with HTTPS
- Lead Qualification Service: internal only, not publicly exposed — n8n calls it via internal Docker network
- Counsellor notifications: rate-limited (deduplicate on `lead_id`)

---

## Observability

Every meaningful event written to `scoring_events` table:
- `lead_id`, `event_type`, `old_value`, `new_value`, `timestamp`

Event types: `STATE_TRANSITION`, `SCORE_UPDATED`, `ESCALATION_TRIGGERED`, `NURTURE_QUEUED`, `MESSAGE_SENT`, `MESSAGE_RECEIVED`, `GROQ_CALL`, `GROQ_ERROR`

Log levels: Lead Qualification Service emits structured JSON logs.

n8n execution history provides workflow-level audit trail.

---

## Retry / Failure Handling

| Failure | Strategy |
|---------|----------|
| Meta API send fails | Retry 3x with exponential backoff (n8n built-in retry) |
| Groq API fails | Fallback: treat free-text as unrecognized, ask user to use numbered option |
| Lead Qualification Service unreachable | n8n retries webhook call 3x; logs error execution |
| PostgreSQL connection fail | Service returns 503; n8n retries |
| Duplicate webhook delivery | Idempotency: deduplicate on `message_id` before processing |

---

## CRM Integration Stubs

n8n workflow `crm-sync.json` (inactive):
- Triggered by `ESCALATION_TRIGGERED` event
- Reads lead summary from DB
- `TODO: POST to CRM API` — commented placeholder node
- Documented in `docs/crm-integration.md` when CRM is decided

---

## Deployment (Docker Compose on VPS)

See `docs/deployment.md` for full compose spec.

Services:
```
- nginx (reverse proxy, TLS termination)
- n8n (port 5678, internal)
- lead-qualification-service (port 3000, internal only)
- postgres (port 5432, internal only)
- redis (optional, for future queue — included now as lightweight add)
```

---

## What is NOT in scope

- Multi-language support (English only per doc)
- Voice message handling
- Image/document processing
- Multi-agent AI conversation (single-thread per lead)
- Real-time counsellor dashboard (future phase)
