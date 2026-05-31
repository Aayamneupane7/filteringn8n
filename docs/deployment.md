# Deployment Architecture

## Stack

Single VPS (DigitalOcean/Hetzner/Linode). Docker Compose.  
Recommended: 2 vCPU, 4GB RAM — adequate for <500 msgs/day.

---

## Docker Compose Services

```
┌─────────────────────────────────────────┐
│                  VPS                    │
│                                         │
│  :443 (HTTPS)                           │
│    └─► nginx                            │
│          ├─► n8n :5678 (internal)       │
│          └─► (LQS NOT exposed)         │
│                                         │
│  Internal Docker network only:          │
│    n8n ─────────────► lqs:3000          │
│    n8n ─────────────► postgres:5432     │
│    lqs ─────────────► postgres:5432     │
│    lqs ─────────────► n8n:5678          │
└─────────────────────────────────────────┘
```

### `docker-compose.yml` (structure, not final implementation)

```yaml
services:
  nginx:
    image: nginx:alpine
    ports: ["80:80", "443:443"]
    volumes:
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
      - ./certs:/etc/nginx/certs:ro
    depends_on: [n8n]

  n8n:
    image: n8nio/n8n:latest
    environment:
      - N8N_HOST=your-domain.com
      - N8N_PORT=5678
      - N8N_PROTOCOL=https
      - DB_TYPE=postgresdb
      - DB_POSTGRESDB_HOST=postgres
      - DB_POSTGRESDB_DATABASE=n8n
      - DB_POSTGRESDB_USER=${POSTGRES_USER}
      - DB_POSTGRESDB_PASSWORD=${POSTGRES_PASSWORD}
      - EXECUTIONS_DATA_PRUNE=true
      - EXECUTIONS_DATA_MAX_AGE=168  # 7 days
    volumes:
      - n8n_data:/home/node/.n8n
    depends_on: [postgres]

  lead-qualification-service:
    build: ./lqs
    environment:
      - DATABASE_URL=postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@postgres:5432/leaddb
      - N8N_SEND_MESSAGE_WEBHOOK=http://n8n:5678/webhook/send-message
      - N8N_ESCALATE_WEBHOOK=http://n8n:5678/webhook/escalate-lead
      - GROQ_API_KEY=${GROQ_API_KEY}
      - LOG_LEVEL=info
    depends_on: [postgres]
    # NOT exposed publicly — internal only

  postgres:
    image: postgres:16-alpine
    environment:
      - POSTGRES_USER=${POSTGRES_USER}
      - POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
      - POSTGRES_MULTIPLE_DATABASES=n8n,leaddb
    volumes:
      - postgres_data:/var/lib/postgresql/data
    # NOT exposed publicly

volumes:
  n8n_data:
  postgres_data:
```

---

## Environment File (`.env` — not committed)

```
POSTGRES_USER=appuser
POSTGRES_PASSWORD=<strong-random-password>
GROQ_API_KEY=<from Groq console>
META_ACCESS_TOKEN=<from Meta developer console>
META_PHONE_NUMBER_ID=<from Meta>
META_WEBHOOK_VERIFY_TOKEN=<random 32-char string>
COUNSELLOR_WA_NUMBER=+977XXXXXXXXXX
```

---

## TLS / HTTPS

Options (pick one):
1. **Caddy** instead of Nginx — auto-handles Let's Encrypt. Simplest.
2. **Certbot + Nginx** — manual cert renewal via cron or systemd timer.

Caddy recommended for simplicity on single-server setup.

---

## Meta Webhook Setup

1. Deploy stack, confirm HTTPS working on your domain
2. Meta Developer Console → WhatsApp → Configuration → Webhooks
3. Callback URL: `https://your-domain.com/webhook/whatsapp`
4. Verify token: `META_WEBHOOK_VERIFY_TOKEN` value
5. Subscribe to: `messages`
6. n8n `wa-inbound` workflow handles GET (verification) and POST (messages)

---

## Database Initialization

Run once after first deploy:
```bash
docker compose exec postgres psql -U appuser -d leaddb -f /migrations/001_initial_schema.sql
```

Migration files: `./migrations/001_initial_schema.sql` (contains all DDL from database-schema.md)

---

## Health Checks

```yaml
# Add to lead-qualification-service in compose:
healthcheck:
  test: ["CMD", "curl", "-f", "http://localhost:3000/health"]
  interval: 30s
  timeout: 5s
  retries: 3
```

---

## Backups

PostgreSQL daily backup via cron on host:
```bash
# /etc/cron.daily/backup-leaddb
docker compose exec -T postgres pg_dump -U appuser leaddb | gzip > /backups/leaddb-$(date +%Y%m%d).sql.gz
find /backups -name "leaddb-*.sql.gz" -mtime +30 -delete
```

Minimum: keep 30 days. Ship offsite to object storage (S3/Backblaze B2) for production.

---

## Upgrade Path (if scale exceeds single VPS)

Not needed now. If msgs/day exceeds ~5000:
1. Separate DB server
2. Add Redis + BullMQ queue between n8n and LQS
3. Run 2+ LQS instances behind nginx upstream
4. Consider managed PostgreSQL (DigitalOcean Managed DB)
