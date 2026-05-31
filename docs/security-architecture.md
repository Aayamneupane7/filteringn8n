# Security Architecture

## Threat Model

| Threat | Likelihood | Impact | Mitigation |
|--------|-----------|--------|-----------|
| Fake Meta webhooks (spoofed POSTs) | High | Spam/state corruption | HMAC-SHA256 signature verification |
| Groq API key leak | Medium | API abuse/cost | Env var only, never in code/DB/logs |
| SQL injection via WhatsApp input | Low | DB compromise | Parameterized queries only |
| n8n admin panel exposed | Medium | Full system access | nginx: n8n behind auth, IP allowlist |
| LQS exposed publicly | Low if configured right | Bypass signature check | LQS on internal Docker network only |
| Message replay attacks | Medium | Duplicate processing | Deduplicate on `wa_message_id` |
| PII in logs | Medium | Compliance/privacy | Redact `wa_id` in debug logs |

---

## Controls

### 1. Meta Webhook Verification

Every POST to `/webhook/whatsapp` must:
1. Contain `X-Hub-Signature-256` header
2. HMAC-SHA256 of raw request body with `META_WEBHOOK_VERIFY_TOKEN` must match header value
3. If mismatch → return 403, log attempt, do not process

n8n Code node performs this check before any other processing.

### 2. Secrets Management

All secrets via environment variables. Never:
- Hardcoded in source code
- In n8n workflow JSON (use n8n Credentials store)
- In Docker Compose file (use `.env` file, never committed)
- In database
- In log output

Secrets list:
- `GROQ_API_KEY`
- `META_ACCESS_TOKEN`
- `META_PHONE_NUMBER_ID`
- `META_WEBHOOK_VERIFY_TOKEN`
- `POSTGRES_PASSWORD`

### 3. Network Isolation

```
Public internet → nginx (port 443) → n8n only
                                   
Internal Docker network:
  n8n ↔ lqs ↔ postgres (no public ports)
```

LQS has no public port binding. Only reachable from n8n on internal network.
PostgreSQL has no public port binding.

### 4. Idempotency / Replay Protection

`messages.wa_message_id` has UNIQUE constraint.  
On duplicate webhook delivery: `INSERT ... ON CONFLICT DO NOTHING` → return 200 to Meta without reprocessing.

### 5. n8n Admin Security

- n8n served via nginx with HTTPS
- n8n basic auth enabled (`N8N_BASIC_AUTH_ACTIVE=true`)
- Optionally: restrict `/` (n8n admin) to specific IP ranges via nginx; keep `/webhook/*` open

### 6. PII Handling

WhatsApp phone numbers (`wa_id`) are PII. Controls:
- Not logged at DEBUG level in LQS
- DB access restricted to app user (no direct external access)
- Postgres backups encrypted at rest (use `pgcrypto` or filesystem encryption)
- No `wa_id` sent to Groq API (only user message text)

### 7. Input Validation

LQS validates all inbound webhook payloads before processing:
- Required fields present: `wa_id`, `message_id`, `content`
- `wa_id` matches E.164 format: `/^\+[1-9]\d{7,14}$/`
- `message_id` is non-empty string
- Content length capped at 4096 chars (reject longer — not valid WhatsApp text)

Reject invalid payloads with 400, log event.

---

## Data Retention

| Data | Retention | Reason |
|------|-----------|--------|
| `messages` | 12 months | Audit trail, dispute resolution |
| `scoring_events` | 24 months | Compliance, model improvement |
| `leads` | 36 months | CRM migration readiness |
| `nurture_queue` (sent) | 3 months then archive | Space management |

Implement via scheduled `DELETE` or partition pruning once data grows.
