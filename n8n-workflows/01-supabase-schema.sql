-- ============================================================
-- Alight Group Lead Qualification — Supabase Schema
-- Run this in Supabase SQL Editor before importing n8n workflows
-- All statements are idempotent (safe to re-run)
-- ============================================================

-- Required for pgvector (RAG pipeline)
CREATE EXTENSION IF NOT EXISTS vector;

-- Table 1: leads
-- One row per WhatsApp contact. Updated after every message.
CREATE TABLE IF NOT EXISTS leads (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  platform        TEXT NOT NULL DEFAULT 'whatsapp',
  sender_id       TEXT NOT NULL,                    -- E.164 phone number
  session_key     TEXT NOT NULL UNIQUE,             -- 'whatsapp:+977XXXXXXXXXX'
  display_name    TEXT,
  state           TEXT NOT NULL DEFAULT 'GREETING', -- current conversation stage
  -- Qualification answers
  intent          TEXT,   -- SERIOUS | EXPLORING | CHECKING
  course          TEXT,
  study_level     TEXT,   -- DIPLOMA | BACHELOR | MASTER
  preferred_city  TEXT,
  timeline        TEXT,   -- WITHIN_6M | 6_TO_12M | RESEARCHING
  english_test    TEXT,   -- IELTS | PTE | NONE
  english_score   TEXT,
  financial_ready TEXT,   -- FULL | PARTIAL | NEEDS_GUIDANCE
  qualification   TEXT,   -- PLUS2 | BACHELOR | MASTER | OTHER
  field_of_study  TEXT,
  grad_year       TEXT,
  gpa             TEXT,
  preferred_college TEXT,
  -- Scoring
  score           INTEGER NOT NULL DEFAULT 0,
  status          TEXT NOT NULL DEFAULT 'IN_PROGRESS', -- IN_PROGRESS | HOT | LOW
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_leads_session_key ON leads(session_key);
CREATE INDEX IF NOT EXISTS idx_leads_status ON leads(status);
CREATE INDEX IF NOT EXISTS idx_leads_state_score_updated ON leads (state, score, updated_at);

-- Table 2: messages
-- Append-only log. One row per message in/out.
CREATE TABLE IF NOT EXISTS messages (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_key     TEXT NOT NULL REFERENCES leads(session_key),
  wa_message_id   TEXT UNIQUE,              -- Meta message ID for deduplication
  direction       TEXT NOT NULL,            -- inbound | outbound
  content         TEXT NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_messages_session_key ON messages(session_key);
CREATE INDEX IF NOT EXISTS idx_messages_wa_message_id ON messages(wa_message_id);
-- Partial unique index supports ON CONFLICT (wa_message_id) DO NOTHING with nulls
CREATE UNIQUE INDEX IF NOT EXISTS uq_messages_wa_id ON messages (wa_message_id) WHERE wa_message_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_messages_session_created ON messages (session_key, created_at);

-- Auto-update updated_at on leads
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS leads_updated_at ON leads;
CREATE TRIGGER leads_updated_at
  BEFORE UPDATE ON leads
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ── knowledge_chunks (RAG knowledge base) ────────────────────────────────────
CREATE TABLE IF NOT EXISTS knowledge_chunks (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  source       TEXT NOT NULL,                  -- 'conversation'
  content      TEXT NOT NULL,                  -- "Q: ...\nA: ..."
  content_hash TEXT GENERATED ALWAYS AS (md5(content)) STORED,
  embedding    VECTOR(1024) NOT NULL,
  metadata     JSONB NOT NULL DEFAULT '{}',    -- { topic, lead_score, session_key, week }
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (content_hash)
);

-- HNSW index for fast cosine similarity search (better than ivfflat on growing tables)
CREATE INDEX IF NOT EXISTS idx_kchunks_embedding
  ON knowledge_chunks USING hnsw (embedding vector_cosine_ops);
