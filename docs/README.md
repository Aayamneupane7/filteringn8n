# Alight Group — WhatsApp Lead Qualification System

## Planning Documents Index

| Document | Purpose |
|----------|---------|
| [System Architecture](./system-architecture.md) | Full system design, component responsibilities, data flows |
| [Database Schema](./database-schema.md) | PostgreSQL tables, indexes, key queries |
| [Lead Qualification Service](./lead-qualification-service.md) | LQS API, state machine, scoring, Groq integration |
| [n8n Workflows](./n8n-workflows.md) | Workflow definitions and responsibilities |
| [Deployment](./deployment.md) | Docker Compose, VPS setup, TLS, backups |
| [AI Evaluation Strategy](./ai-evaluation-strategy.md) | Groq NLU evaluation process and test cases |
| [Security Architecture](./security-architecture.md) | Threat model, controls, data retention |
| [CRM Integration](./crm-integration.md) | Stub — implement when CRM selected |

## ADRs

| ADR | Decision |
|-----|---------|
| [ADR-001](./adrs/ADR-001-n8n-vs-custom-service.md) | n8n = orchestration only; business logic in separate LQS |
| [ADR-002](./adrs/ADR-002-deterministic-scoring.md) | Deterministic arithmetic scoring, not AI-judged |
| [ADR-003](./adrs/ADR-003-groq-nlu-scope.md) | Groq used only for free-text NLU extraction |
| [ADR-004](./adrs/ADR-004-whatsapp-message-strategy.md) | Template vs. session message rules |

---

## Key Design Decisions (TL;DR)

1. **n8n does routing/scheduling/notifications only** — no business logic in n8n
2. **Custom Node.js service (LQS)** owns state machine, scoring, Groq calls
3. **Score is deterministic math** — not AI judgment — fully auditable
4. **Groq called ≤4 times per lead** — only for free-text field normalization
5. **PostgreSQL is single source of truth** — all state and audit events
6. **Groq failures never block conversations** — always fall back to `OTHER`
7. **WhatsApp templates required** for opening, reminders, and nurture messages
8. **LQS not publicly exposed** — internal Docker network only

---

## Qualification Rules (from client doc)

| Criterion | Points |
|-----------|--------|
| Serious intent | +20 |
| Timeline ≤ 6 months | +20 |
| Has English test | +15 |
| Financially prepared | +20 |
| Course specified | +10 |
| All questions answered | +10 |
| Fast response time | +5 |
| **Maximum** | **100** |

| Score | Action |
|-------|--------|
| 70+ | HOT — escalate to counsellor immediately |
| 40–69 | WARM — add to 3-day nurture |
| 0–39 | LOW — add to weekly educational content |

---

## Prerequisites Before Go-Live

- [ ] Meta WhatsApp Business Account approved
- [ ] 4 message templates submitted and approved (allow 2-3 days)
- [ ] VPS provisioned with domain + HTTPS
- [ ] PostgreSQL initialized with schema
- [ ] Groq API key provisioned (`GROQ_API_KEY`)
- [ ] n8n workflows imported and activated
- [ ] LQS Docker image built and deployed
- [ ] Webhook URL registered in Meta Developer Console
- [ ] Counsellor WhatsApp number configured
- [ ] Test end-to-end with 3 scenarios: HOT, WARM, LOW
