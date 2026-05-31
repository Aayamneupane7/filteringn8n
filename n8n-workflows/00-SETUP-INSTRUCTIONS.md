# Setup Instructions — Alight Group WhatsApp Lead Qualification

## Step 1: Run SQL in Supabase

1. Open Supabase → SQL Editor
2. Paste contents of `01-supabase-schema.sql`
3. Click Run
4. Verify: Tables `leads` and `messages` appear in Table Editor

Get your PostgreSQL connection string:
- Supabase Dashboard → Settings → Database → Connection string → URI
- Format: `postgresql://postgres:[PASSWORD]@db.[REF].supabase.co:5432/postgres`

---

## Step 2: Create n8n Credentials

In n8n → Settings → Credentials, create these 3 credentials:

### Credential 1: Supabase PostgreSQL
- Type: **Postgres**
- Name: `Supabase PostgreSQL`
- Host: `db.[your-ref].supabase.co`
- Port: `5432`
- Database: `postgres`
- User: `postgres`
- Password: your Supabase DB password
- SSL: **Require**

### Credential 2: Groq API Key
- Type: **HTTP Header Auth**
- Name: `Groq API Key`
- Header Name: `Authorization`
- Header Value: `Bearer YOUR_GROQ_API_KEY`

### Credential 3: Meta WhatsApp Bearer Token
- Type: **HTTP Header Auth**
- Name: `Meta WhatsApp Bearer Token`
- Header Name: `Authorization`
- Header Value: `Bearer YOUR_META_ACCESS_TOKEN`

---

## Step 3: Set n8n Environment Variables

In n8n → Settings → Environment Variables (or your Docker/systemd config):

```
META_PHONE_NUMBER_ID=your_phone_number_id_from_meta
META_WEBHOOK_VERIFY_TOKEN=any_random_string_you_choose
COUNSELLOR_WA_NUMBER=+977XXXXXXXXXX   ← set counsellor's number here
```

---

## Step 4: Import Workflow

1. n8n → Workflows → Import from File
2. Select `02-whatsapp-lead-qualification.json`
3. After import, open each node marked with ⚠️ and assign the correct credentials:
   - All Postgres nodes → `Supabase PostgreSQL`
   - `Groq Conversation Brain` → `Groq API Key`
   - `Send WhatsApp Reply`, `Notify Counsellor (WhatsApp)`, `Send Low Priority Close` → `Meta WhatsApp Bearer Token`

---

## Step 5: Configure Meta Webhook

1. Meta Developer Console → Your WhatsApp App → Configuration → Webhooks
2. **Callback URL:** `https://n8n.goodworksonearth.org/webhook/whatsapp`
3. **Verify Token:** same value as `META_WEBHOOK_VERIFY_TOKEN` env var
4. Subscribe to: **messages**
5. Click Verify and Save

---

## Step 6: Activate Workflow

Toggle the workflow to **Active** in n8n.

---

## Step 7: Test

Send a WhatsApp message to your business number.

Expected flow:
1. n8n receives webhook → 200 ACK sent to Meta
2. Lead created in `leads` table with state `GREETING`
3. Bot replies with warm welcome + first question
4. Each reply advances state, updates lead fields
5. After all 11 questions: score calculated
6. Score ≥ 70 → counsellor gets WhatsApp notification with lead summary
7. Score < 70 → user gets polite closing message

Check n8n execution logs if anything fails.

---

## Scoring Reference

| Signal | Points |
|--------|--------|
| Intent = SERIOUS | +20 |
| Timeline = WITHIN_6M | +20 |
| English test (IELTS/PTE) | +15 |
| Financially FULL | +20 |
| Course specified | +10 |
| Completed all questions | +10 |
| **Max** | **95** |

**≥ 70 = HOT** → counsellor notified  
**< 70 = LOW** → polite close

---

## Files

| File | Purpose |
|------|---------|
| `01-supabase-schema.sql` | Run in Supabase SQL Editor first |
| `02-whatsapp-lead-qualification.json` | Import into n8n |
| `00-SETUP-INSTRUCTIONS.md` | This file |
