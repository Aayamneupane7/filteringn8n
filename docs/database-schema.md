# Database Schema

## Overview

PostgreSQL. All lead state, conversation history, messages, and audit events stored here.

---

## Tables

### `leads`

Primary record per WhatsApp contact.

```sql
CREATE TABLE leads (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    wa_id           TEXT NOT NULL UNIQUE,      -- WhatsApp phone number (E.164)
    display_name    TEXT,                       -- WhatsApp profile name
    status          TEXT NOT NULL DEFAULT 'NEW',
                    -- NEW | QUALIFYING | HOT | WARM | LOW | DISQUALIFIED
    score           INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Qualification fields
    intent          TEXT,   -- SERIOUS | EXPLORING | CHECKING
    course          TEXT,   -- normalized course name
    study_level     TEXT,   -- DIPLOMA | BACHELOR | MASTER
    preferred_city  TEXT,   -- SYDNEY | MELBOURNE | BRISBANE | ADELAIDE | PERTH | DARWIN | UNDECIDED
    timeline        TEXT,   -- WITHIN_6M | 6_TO_12M | RESEARCHING
    english_test    TEXT,   -- IELTS | PTE | NONE
    english_score   NUMERIC(3,1),
    financial_ready TEXT,   -- FULL | PARTIAL | NEEDS_GUIDANCE
    qualification   TEXT,   -- PLUS2 | BACHELOR | MASTER | OTHER
    field_of_study  TEXT,
    grad_year       INTEGER,
    gpa             TEXT,
    preferred_college TEXT,

    -- Scoring breakdown (denormalized for audit)
    score_intent        INTEGER NOT NULL DEFAULT 0,
    score_timeline      INTEGER NOT NULL DEFAULT 0,
    score_english       INTEGER NOT NULL DEFAULT 0,
    score_financial     INTEGER NOT NULL DEFAULT 0,
    score_course        INTEGER NOT NULL DEFAULT 0,
    score_completion    INTEGER NOT NULL DEFAULT 0,
    score_response_time INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX idx_leads_wa_id ON leads(wa_id);
CREATE INDEX idx_leads_status ON leads(status);
```

### `conversations`

One active conversation per lead. Tracks state machine position.

```sql
CREATE TABLE conversations (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lead_id         UUID NOT NULL REFERENCES leads(id),
    state           TEXT NOT NULL DEFAULT 'INIT',
                    -- INIT | OPENING_SENT | INTENT_FILTER | STUDY_GOAL |
                    -- TIMELINE | ENGLISH_READINESS | FINANCIAL |
                    -- ACADEMIC_PROFILE | COLLEGE_PREF | SCORING_COMPLETE |
                    -- ESCALATED_HOT | NURTURE_WARM | NURTURE_LOW | CLOSED
    current_question TEXT,              -- e.g. 'Q1', 'Q5', 'Q11_FOLLOWUP'
    waiting_since   TIMESTAMPTZ,        -- when last question was sent
    reminder_sent   BOOLEAN DEFAULT FALSE,
    completed_at    TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_conversations_lead_id ON conversations(lead_id);
CREATE INDEX idx_conversations_state ON conversations(state);
CREATE INDEX idx_conversations_waiting ON conversations(waiting_since) WHERE state NOT IN ('SCORING_COMPLETE','ESCALATED_HOT','NURTURE_WARM','NURTURE_LOW','CLOSED');
```

### `messages`

Full message log. Immutable audit trail.

```sql
CREATE TABLE messages (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lead_id         UUID NOT NULL REFERENCES leads(id),
    conversation_id UUID NOT NULL REFERENCES conversations(id),
    wa_message_id   TEXT UNIQUE,            -- Meta message ID (for deduplication)
    direction       TEXT NOT NULL,           -- INBOUND | OUTBOUND
    content         TEXT NOT NULL,
    content_type    TEXT NOT NULL DEFAULT 'text',  -- text | interactive | template
    stage           TEXT,                   -- which stage this belongs to
    received_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_messages_lead_id ON messages(lead_id);
CREATE INDEX idx_messages_wa_message_id ON messages(wa_message_id);
```

### `scoring_events`

Append-only audit log of every state change and scoring event.

```sql
CREATE TABLE scoring_events (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lead_id         UUID NOT NULL REFERENCES leads(id),
    event_type      TEXT NOT NULL,
                    -- STATE_TRANSITION | SCORE_UPDATED | ESCALATION_TRIGGERED |
                    -- NURTURE_QUEUED | MESSAGE_SENT | MESSAGE_RECEIVED |
                    -- GROQ_CALL | GROQ_ERROR | REMINDER_SENT
    old_value       TEXT,
    new_value       TEXT,
    metadata        JSONB,                  -- extra context (score breakdown, groq response, etc)
    occurred_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_scoring_events_lead_id ON scoring_events(lead_id);
CREATE INDEX idx_scoring_events_type ON scoring_events(event_type);
CREATE INDEX idx_scoring_events_occurred ON scoring_events(occurred_at);
```

### `nurture_queue`

Tracks scheduled follow-up messages for warm/low leads.

```sql
CREATE TABLE nurture_queue (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lead_id         UUID NOT NULL REFERENCES leads(id),
    sequence_type   TEXT NOT NULL,          -- WARM_3DAY | LOW_WEEKLY
    send_at         TIMESTAMPTZ NOT NULL,
    sent            BOOLEAN NOT NULL DEFAULT FALSE,
    sent_at         TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_nurture_queue_send_at ON nurture_queue(send_at) WHERE sent = FALSE;
```

---

## Key Queries

### Find leads awaiting 2hr follow-up
```sql
SELECT l.wa_id, c.id as conv_id
FROM conversations c
JOIN leads l ON l.id = c.lead_id
WHERE c.state = 'OPENING_SENT'
  AND c.reminder_sent = FALSE
  AND c.waiting_since < now() - INTERVAL '2 hours';
```

### Leads due for warm nurture
```sql
SELECT l.wa_id, n.id as queue_id
FROM nurture_queue n
JOIN leads l ON l.id = n.lead_id
WHERE n.sequence_type = 'WARM_3DAY'
  AND n.sent = FALSE
  AND n.send_at <= now();
```

### Full lead summary (counsellor handover)
```sql
SELECT l.*, c.state, c.completed_at
FROM leads l
JOIN conversations c ON c.lead_id = l.id
WHERE l.wa_id = $1
ORDER BY c.created_at DESC
LIMIT 1;
```
