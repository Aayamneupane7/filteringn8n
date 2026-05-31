# AI Evaluation Strategy

## What Needs Evaluation

Groq is used for 4 NLU extraction tasks. Each must be evaluated for accuracy and failure modes.

---

## Evaluation Dimensions

### 1. Course Name Extraction (Q1)

**Input:** Raw user text  
**Expected output:** One of: `NURSING | IT | ECE | MBA | COOKERY | ENGINEERING | MCA | MASTER | OTHER`

**Test cases to cover:**
- Exact match: "Nursing" → `NURSING`
- Lowercase: "nursing" → `NURSING`
- Colloquial: "I want to do IT stuff" → `IT`
- Misspelled: "Engeneering" → `ENGINEERING`
- Unrecognized: "Astrology" → `OTHER` with `recognized: false`
- Multi-intent: "IT or MBA" → pick primary or `OTHER`
- Empty: "" → `OTHER`
- Non-English: test with common Nepali romanization (likely client market)

**Pass threshold:** 90%+ on test set before go-live

### 2. Field of Study Extraction (Q8)

Same pattern as Q1. Valid values: `MANAGEMENT | SCIENCE | IT | EDUCATION | ENGINEERING | MCA | OTHER`

### 3. English Score Parsing

**Input:** Raw text like "6.5 in ielts" / "I got 79 in PTE" / "my score is 7"  
**Expected output:** `{ score: 6.5 }` (numeric only — test context already known from Q5)

**Edge cases:** "band 7", "overall 6.0", "7.5 in each", no number present

### 4. College Name Extraction

**Input:** Free text college/university name  
**Expected output:** `{ college: "<normalized>"}` — normalize casing, remove trailing noise

---

## Evaluation Process

### Before Go-Live

1. Collect 50+ real user inputs per extraction task (use test conversations with Alight Group staff)
2. Run all inputs through Groq with production prompt + settings (temperature=0)
3. Manually label expected outputs
4. Calculate accuracy per task
5. For failures: decide — adjust prompt, add to closed list, or accept `OTHER` fallback

### Ongoing (Post-Launch)

- Log every Groq call and response to `scoring_events.metadata`
- Weekly: query `SELECT metadata FROM scoring_events WHERE event_type = 'GROQ_CALL'`
- Flag cases where `recognized = false` more than 20% of time → prompt may need adjustment
- Flag cases where downstream score was wrong due to misextraction (requires counsellor feedback loop)

---

## Groq Prompt Template (for review)

```
Task: Extract the study course from the user's message.
Return ONLY valid JSON. No explanation.

Valid course values: NURSING, IT, ECE, MBA, COOKERY, ENGINEERING, MCA, MASTER, OTHER
If course is not in the list or unclear, return {"course": "OTHER", "recognized": false}
If course is recognized, return {"course": "<VALUE>", "recognized": true}

User message: "{user_input}"
```

Settings: `model=compound-beta-mini`, `temperature=0`, `max_tokens=50`

---

## Failure Mode Handling

| Failure | Detection | Response |
|---------|-----------|----------|
| Groq timeout | `fetch` timeout > 5s | Log GROQ_ERROR, set field to OTHER, continue |
| Invalid JSON returned | JSON.parse throws | Log GROQ_ERROR, set field to OTHER, continue |
| Recognized=false | Check flag in response | Accepted — field stored as OTHER, score component = 0 |
| Score = 0 on course due to OTHER | — | Lead may still qualify on other criteria (max 90 without course points) |

**Critical constraint:** Groq failures must NEVER block or stall a conversation. Always have a synchronous fallback.

---

## Model Selection Note

`compound-beta-mini` (Groq's agentic model) is reasonable but may be overkill for simple extraction. Consider `llama-3.1-8b-instant` for lower latency and cost. Evaluate both on the test set above and pick based on accuracy/speed tradeoff.
