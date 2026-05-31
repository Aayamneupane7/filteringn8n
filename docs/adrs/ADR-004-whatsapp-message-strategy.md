# ADR-004: WhatsApp Message Strategy (Templates vs. Session Messages)

**Status:** Accepted  
**Date:** 2026-05-26

## Context

Meta WhatsApp Business API has strict rules about message types:
- **Template messages** — pre-approved by Meta. Can be sent any time (including 24hr window open/close). Required for first outbound contact and re-engagement after 24hr window.
- **Session messages** — free-form text. Can only be sent within 24hr of last user message.

## Decision

1. **Opening message** → Template (user may not have messaged recently)
2. **All qualification questions** → Session messages (sent within active conversation window)
3. **2hr reminder** → Template (window may have closed)
4. **Warm/Low nurture messages** → Templates (sent days/weeks later)
5. **Hot lead confirmation to user** → Session message (sent during active flow)
6. **Counsellor notification** → Session message (different number, always active)

## Template Requirements

Templates must be submitted to Meta for approval before use. Required templates:

| Template Name | Purpose | Estimated Approval Time |
|--------------|---------|------------------------|
| `alight_welcome` | Opening message | 24-48 hours |
| `alight_reminder_2hr` | No-reply follow-up | 24-48 hours |
| `alight_warm_followup` | 3-day nurture | 24-48 hours |
| `alight_weekly_edu` | Weekly educational content | 24-48 hours |

## Consequences

- Template approval required before go-live — factor into project timeline (minimum 2-3 days buffer)
- Template content must match approved text exactly — no dynamic changes to body
- Session message window tracked via `messages.received_at` — LQS checks window before deciding message type
- 24hr window check: `SELECT MAX(received_at) FROM messages WHERE lead_id = $1 AND direction = 'INBOUND'` — if > 24hr ago, use template
