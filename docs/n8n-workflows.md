# n8n Workflow Definitions

## Design Principle

n8n handles: **webhook routing**, **message sending**, **scheduling**, **notifications**.  
n8n does NOT handle: scoring, state management, response parsing, business logic.

All business logic lives in the Lead Qualification Service (LQS).

---

## Workflow List

| Workflow | Trigger | Purpose |
|----------|---------|---------|
| `wa-inbound` | Meta webhook POST | Verify signature → forward to LQS |
| `wa-send-message` | HTTP call from LQS | Send WhatsApp message via Meta API |
| `escalate-hot-lead` | HTTP call from LQS | Notify counsellor + stub CRM sync |
| `schedule-reminders` | Cron every 15min | Find + send 2hr no-reply reminders |
| `schedule-warm-nurture` | Cron daily 9am | Send 3-day warm follow-ups |
| `schedule-low-nurture` | Cron weekly Monday 9am | Send weekly educational content |

---

## `wa-inbound` Workflow

```
Webhook (POST /webhook/whatsapp)
  └─► Verify HMAC-SHA256 signature
        ├─► [invalid] → Return 403, log error
        └─► [valid] → Return 200 immediately (Meta requires fast ACK)
              └─► HTTP POST to LQS /process-message
                    ├─► [LQS error] → Log to n8n execution + retry 3x backoff
                    └─► [success] → Done
```

**Notes:**
- ACK Meta immediately with 200 before calling LQS (Meta will retry if no 200 within 5s)
- Use n8n's "Respond to Webhook" node before the LQS call
- HMAC verification: `X-Hub-Signature-256` header, secret from `META_WEBHOOK_VERIFY_TOKEN` env

---

## `wa-send-message` Workflow

Called by LQS via HTTP. LQS never calls Meta directly — all outbound goes through n8n.

```
Webhook (POST /webhook/send-message)
  Body: { wa_id, message_type, content }
  └─► HTTP POST Meta Graph API
        ├─► [failure] → Retry 3x exponential backoff
        │         └─► [still failing] → Log error, return 502 to LQS
        └─► [success] → Return 200 + meta message_id
```

**Why LQS calls n8n to send:** Centralizes Meta API credential management and retry logic in one place. LQS stays stateless.

---

## `escalate-hot-lead` Workflow

```
Webhook (POST /webhook/escalate-lead)
  Body: { lead_id }
  └─► HTTP GET LQS /lead-summary/:lead_id
        └─► Format counsellor handover card (n8n Set node)
              └─► Send WhatsApp to counsellor number
                    └─► [optional stub] CRM sync node (disabled by default)
                          └─► Log escalation event
```

Counsellor message format:
```
📌 *HOT LEAD — Action Required*

Name: {{display_name}}
WhatsApp: {{wa_id}}
Score: {{score}}/100

Course: {{course}}
Level: {{study_level}}
City: {{preferred_city}}
Timeline: {{timeline}}
English: {{english_test}} {{english_score}}
Financial: {{financial_ready}}
Qualification: {{qualification}} ({{grad_year}})

Reply to lead directly on WhatsApp or book via system.
```

---

## `schedule-reminders` Workflow (Cron: every 15min)

```
Cron trigger
  └─► Postgres query: leads in OPENING_SENT, no reply 2hr+, reminder not sent
        └─► [for each lead]
              └─► Call wa-send-message webhook
                    └─► Update conversations.reminder_sent = TRUE
```

---

## `schedule-warm-nurture` Workflow (Cron: daily 9am local)

```
Cron trigger
  └─► Postgres query: nurture_queue WHERE type=WARM_3DAY AND send_at <= now() AND sent=FALSE
        └─► [for each]
              └─► Call wa-send-message webhook
                    └─► Update nurture_queue.sent = TRUE, sent_at = now()
```

---

## `schedule-low-nurture` Workflow (Cron: Monday 9am)

```
Cron trigger
  └─► Postgres query: nurture_queue WHERE type=LOW_WEEKLY AND send_at <= now() AND sent=FALSE
        └─► [for each]
              └─► Call wa-send-message webhook
                    └─► Update nurture_queue.sent = TRUE, sent_at = now()
                    └─► Insert next week's entry into nurture_queue
```

---

## Environment Variables (n8n)

Set in n8n instance settings or Docker Compose env:

```
META_ACCESS_TOKEN=<whatsapp business api token>
META_PHONE_NUMBER_ID=<your phone number id>
META_WEBHOOK_VERIFY_TOKEN=<random secret for webhook verification>
LQS_BASE_URL=http://lead-qualification-service:3000
COUNSELLOR_WA_NUMBER=<counsellor E.164 phone>
```

---

## n8n Credentials Needed

| Credential | Type | Used in |
|-----------|------|---------|
| Meta Graph API | HTTP Header Auth | wa-send-message, escalate-hot-lead |
| PostgreSQL | Postgres | schedule-* workflows |
| (stub) CRM | HTTP Basic/Bearer | escalate-hot-lead (disabled) |
