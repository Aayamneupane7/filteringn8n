# CRM Integration (Stub)

**Status:** Not implemented. Architecture stub only. Implement when CRM is selected.

---

## Integration Point

CRM sync triggered after hot lead escalation. In n8n workflow `escalate-hot-lead`, a disabled node exists:

```
[HTTP Request → CRM API]  ← DISABLED until CRM decided
```

---

## Data Contract (what will be sent)

When CRM is decided, the payload sent will be:

```json
{
  "source": "whatsapp_qualification",
  "external_id": "<lead.id>",
  "contact": {
    "phone": "<lead.wa_id>",
    "name": "<lead.display_name>"
  },
  "qualification": {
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
    "preferred_college": "RMIT University"
  },
  "qualified_at": "2024-01-15T10:45:00Z"
}
```

---

## CRM Candidates and Integration Notes

### HubSpot
- REST API: `POST /crm/v3/objects/contacts`
- Map `wa_id` → HubSpot phone property
- Map qualification fields → custom HubSpot properties (create in CRM first)
- Use HubSpot OAuth or Private App token

### Zoho CRM
- REST API: `POST /crm/v2/Leads`
- Common in South Asia region — likely fit for Alight Group's market
- Map fields to Zoho Lead module
- Use Zoho OAuth 2.0

### Custom Internal
- Will need API spec from client
- Implement as simple HTTP POST to provided endpoint

---

## Implementation Steps (when CRM decided)

1. Confirm CRM choice with client
2. Create custom fields in CRM for qualification data
3. Obtain API credentials
4. Enable + configure the stub node in `escalate-hot-lead` workflow
5. Test with 3 synthetic hot leads
6. Confirm records appear correctly in CRM
7. Handle duplicate detection (check if `wa_id` already exists as contact)
