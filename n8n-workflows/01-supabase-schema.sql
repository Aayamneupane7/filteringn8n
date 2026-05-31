-- ============================================================
-- Alight Group Lead Qualification — Supabase Schema
-- Run this in Supabase SQL Editor before importing n8n workflows
-- ============================================================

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
