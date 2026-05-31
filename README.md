# filteringn8n

**Alight Group — WhatsApp Lead Qualification System**

Automated WhatsApp chatbot that qualifies student leads for Australian education consultancy, scores them 0–100, and instantly notifies counsellors only for high-intent leads.

---

## What This Is

A self-contained n8n workflow that:
1. Receives WhatsApp messages via Meta Cloud API webhook
2. Runs a structured 11-question qualification conversation (powered by Groq AI)
3. Scores each lead deterministically (0–100)
4. Routes to counsellor (HOT ≥ 70), warm nurture (WARM 40–69), or polite close (LOW < 40)
5. Stores everything in Supabase (PostgreSQL)

---

## Files in This Repo

| File | Purpose |
|------|---------|
| `n8n-workflows/00-SETUP-INSTRUCTIONS.md` | Step-by-step setup guide — start here |
| `n8n-workflows/01-supabase-schema.sql` | Database schema — run in Supabase SQL Editor first |
| `n8n-workflows/02-whatsapp-lead-qualification.json` | n8n workflow — import into your n8n instance |

---

## Stack

| Layer | Technology |
|-------|-----------|
| Automation / Workflow | [n8n](https://n8n.io) (self-hosted) |
| Database | Supabase (PostgreSQL) |
| AI / NLU | Groq API (`llama-3.1-8b-instant`) |
| WhatsApp Channel | Meta Cloud API (WhatsApp Business) |

---

## Database (Supabase)

Two tables created by `01-supabase-schema.sql`:

### `leads` table
One row per WhatsApp contact. Updated after every message.

| Column | Type | Description |
|--------|------|-------------|
| `id` | UUID | Primary key (auto-generated) |
| `platform` | TEXT | Always `whatsapp` |
| `sender_id` | TEXT | E.164 phone number (e.g. `+61412345678`) |
| `session_key` | TEXT (unique) | `whatsapp:+61412345678` — deduplication key |
| `display_name` | TEXT | WhatsApp profile name |
| `state` | TEXT | Current conversation stage (see flow below) |
| `intent` | TEXT | `SERIOUS` / `EXPLORING` / `CHECKING` |
| `course` | TEXT | e.g. `NURSING`, `IT`, `MBA` |
| `study_level` | TEXT | `DIPLOMA` / `BACHELOR` / `MASTER` |
| `preferred_city` | TEXT | `SYDNEY` / `MELBOURNE` / `BRISBANE` / etc. |
| `timeline` | TEXT | `WITHIN_6M` / `6_TO_12M` / `RESEARCHING` |
| `english_test` | TEXT | `IELTS` / `PTE` / `NONE` |
| `english_score` | TEXT | e.g. `6.5` |
| `financial_ready` | TEXT | `FULL` / `PARTIAL` / `NEEDS_GUIDANCE` |
| `qualification` | TEXT | `PLUS2` / `BACHELOR` / `MASTER` / `OTHER` |
| `field_of_study` | TEXT | e.g. `SCIENCE`, `MANAGEMENT` |
| `grad_year` | TEXT | Year of graduation |
| `gpa` | TEXT | GPA or percentage |
| `preferred_college` | TEXT | Preferred university name |
| `score` | INTEGER | Lead score 0–100 |
| `status` | TEXT | `IN_PROGRESS` / `HOT` / `WARM` / `LOW` |
| `created_at` | TIMESTAMPTZ | Auto-set on creation |
| `updated_at` | TIMESTAMPTZ | Auto-updated on every change (trigger) |

### `messages` table
Append-only log of every message in and out.

| Column | Type | Description |
|--------|------|-------------|
| `id` | UUID | Primary key |
| `session_key` | TEXT (FK → leads) | Links to parent lead |
| `wa_message_id` | TEXT (unique) | Meta's message ID — prevents duplicate processing |
| `direction` | TEXT | `inbound` or `outbound` |
| `content` | TEXT | Full message text |
| `created_at` | TIMESTAMPTZ | Timestamp |

---

## n8n Workflow — Node Map

`02-whatsapp-lead-qualification.json` contains **17 nodes** wired in sequence:

```
WhatsApp Webhook (POST /webhook/whatsapp)
    │
    ├──► ACK Meta (200)              ← Immediately acknowledges Meta (< 5s required)
    │
    └──► Verify Meta Signature       ← Extracts message fields from webhook payload
              │
              ▼
         Skip Non-Messages?          ← Filters out delivery receipts, status pings
              │ (is a message)
              ▼
         Check Duplicate Message     ← Queries messages table by wa_message_id
              │
              ▼
         Normalize Dedup Result
              │
              ▼
         Already Processed?          ← Skip if message already seen
              │ (new message)
              ▼
         Upsert Lead                 ← INSERT or UPDATE leads table
              │
              ▼
         Log Inbound Message         ← Appends to messages table (direction=inbound)
              │
              ▼
         Fetch Lead State            ← Reads current state + all collected fields
              │
              ▼
         Groq Conversation Brain     ← Calls Groq API (llama-3.1-8b-instant)
              │                         Returns: bot_reply, extracted_field,
              │                                  extracted_value, next_state
              ▼
         Parse Groq Response         ← Validates JSON, calculates score if COMPLETE
              │
              ▼
         Build DB Update SQL         ← Builds parameterized UPDATE query dynamically
              │
              ▼
         Update Lead in DB           ← Writes new state + field + score to leads
              │
              ▼
         Send WhatsApp Reply         ← POSTs to Meta Graph API → user gets bot reply
              │
              ▼
         Log Outbound Message        ← Appends to messages table (direction=outbound)
              │
              ▼
         Conversation Complete?
              │ (yes — next_state = COMPLETE)
              ▼
         Score Tier (HOT / WARM / LOW)
              │
         ┌───┴───────────────┐────────────────┐
         ▼                   ▼                ▼
    HOT (≥70)           WARM (40–69)      LOW (<40)
         │                   │                │
         ▼                   ▼                ▼
  Fetch Full Lead     Send Warm Lead    Send Low Priority
  for Summary         Message           Close
         │
         ▼
  Notify Counsellor   ← Sends formatted WhatsApp summary card to counsellor
  (HOT)
```

---

## Conversation Flow & States

| State | Bot Action |
|-------|-----------|
| `GREETING` | Welcome message + ask if seriously planning to study |
| `INTENT` | Ask what they want to study (course name) |
| `COURSE` | Ask study level (Diploma / Bachelors / Masters) |
| `LEVEL` | Ask preferred city in Australia |
| `CITY` | Ask when planning to apply |
| `TIMELINE` | Ask about English test (IELTS / PTE / Not yet) |
| `ENGLISH` | If IELTS/PTE → ask score |
| `ENGLISH_SCORE` | Ask about financial readiness |
| `FINANCIAL` | Ask latest qualification |
| `QUALIFICATION` | Ask field of study |
| `FIELD` | Ask graduation year |
| `GRAD_YEAR` | Ask GPA or percentage |
| `GPA` | Ask if they have a preferred university |
| `COLLEGE_PREF` | If yes → ask college name |
| `COLLEGE_NAME` | → `COMPLETE` |
| `COMPLETE` | Score calculated → route to HOT / WARM / LOW |

---

## Lead Scoring

Scoring is **pure arithmetic — no AI involved**.

| Signal | Points |
|--------|--------|
| Intent = SERIOUS | +20 |
| Timeline = WITHIN_6M | +20 |
| English test = IELTS or PTE | +15 |
| Financial = FULL | +20 |
| Financial = PARTIAL | +10 |
| Course specified | +10 |
| Qualification = BACHELOR or MASTER | +5 |
| All questions completed | +10 |
| **Maximum** | **100** |

### Escalation Thresholds

| Score | Status | Action |
|-------|--------|--------|
| ≥ 70 | 🔴 HOT | Counsellor gets WhatsApp summary card immediately |
| 40–69 | 🟡 WARM | User gets warm nurture message |
| < 40 | 🟢 LOW | User gets polite closing message |

---

## Groq AI Role

Groq (`llama-3.1-8b-instant`) acts as the **conversation brain** — it handles the natural dialogue and extracts structured data. It is called **once per message**.

**What Groq does:**
- Acknowledges the user's answer warmly (1 sentence)
- Asks the next question
- Extracts the structured field value from free-text answers
- Returns the next conversation state

**What Groq does NOT do:**
- Make scoring decisions
- Access the database
- Send messages

**Output format (JSON):**
```json
{
  "bot_reply": "Great choice! Melbourne is a fantastic city for students.",
  "extracted_field": "preferred_city",
  "extracted_value": "MELBOURNE",
  "next_state": "TIMELINE"
}
```

---

## Setup (Quick Reference)

> Full instructions: `n8n-workflows/00-SETUP-INSTRUCTIONS.md`

**Step 1 — Supabase**
- Run `01-supabase-schema.sql` in Supabase SQL Editor
- Get your PostgreSQL connection string from Supabase → Settings → Database

**Step 2 — n8n Credentials** (Settings → Credentials)

| Name | Type | Value |
|------|------|-------|
| `Supabase PostgreSQL` | Postgres | Your Supabase DB host/user/password |
| `Groq API Key` | HTTP Header Auth | `Authorization: Bearer gsk_...` |
| `Meta WhatsApp Bearer Token` | HTTP Header Auth | `Authorization: Bearer <your_meta_token>` |

**Step 3 — n8n Environment Variables**
```
META_PHONE_NUMBER_ID=your_phone_number_id
META_WEBHOOK_VERIFY_TOKEN=any_random_secret_string
COUNSELLOR_WA_NUMBER=+977XXXXXXXXXX
```

**Step 4 — Import Workflow**
- n8n → Workflows → Import from File → select `02-whatsapp-lead-qualification.json`
- Assign credentials to all nodes marked ⚠️

**Step 5 — Meta Webhook**
- Meta Developer Console → WhatsApp → Configuration → Webhooks
- Callback URL: `https://n8n.goodworksonearth.org/webhook/whatsapp`
- Verify Token: same value as `META_WEBHOOK_VERIFY_TOKEN`
- Subscribe to: `messages`

**Step 6 — Activate** the workflow in n8n.

---

## Scoring Quick Reference

| Signal | Points |
|--------|--------|
| Intent = SERIOUS | +20 |
| Timeline = WITHIN_6M | +20 |
| English test (IELTS/PTE) | +15 |
| Financially FULL | +20 |
| Course specified | +10 |
| Completed all questions | +10 |
| **≥ 70 = HOT** → counsellor notified | |
| **< 70 = LOW** → polite close | |
