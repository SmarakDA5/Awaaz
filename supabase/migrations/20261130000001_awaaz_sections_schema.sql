-- Awaaz v33: Multi-Section Locked Architecture (6-Character Access Keys)
-- Clean reset: drops previous single-tenant tables & RPCs and builds a locked
-- multi-section schema where clients can ONLY access data via scoped RPCs.
-- No client can read or modify public.sections — only you via Supabase Dashboard.

-- 0. Clean slate (drops old tables, triggers, sequences, and old RPC signatures)
DROP TABLE IF EXISTS public.raw_reports CASCADE;
DROP TABLE IF EXISTS public.issue_clusters CASCADE;
DROP TABLE IF EXISTS public.sections CASCADE;
DROP SEQUENCE IF EXISTS public.ticket_number_seq CASCADE;

DROP FUNCTION IF EXISTS public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
);
DROP FUNCTION IF EXISTS public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
);
DROP FUNCTION IF EXISTS public.update_cluster_status(UUID, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.update_cluster_status(TEXT, UUID, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.submit_resident_feedback(UUID, BOOLEAN, TEXT);
DROP FUNCTION IF EXISTS public.submit_resident_feedback(TEXT, UUID, BOOLEAN, TEXT);
DROP FUNCTION IF EXISTS public.get_section_tickets(TEXT);
DROP FUNCTION IF EXISTS public.resolve_section_by_code(TEXT);
DROP FUNCTION IF EXISTS public.generate_section_code();

-- Atomic sequence for human-readable ticket codes (AWZ-101, AWZ-102, ...)
CREATE SEQUENCE public.ticket_number_seq START WITH 101;

-- Helper: Cryptographically random, unambiguous 6-char uppercase key (32^6 = 1.07B combinations)
-- Uses PostgreSQL 13+ core gen_random_uuid() — no external extensions needed.
CREATE OR REPLACE FUNCTION public.generate_section_code()
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
SET search_path = public
AS $$
DECLARE
  v_alphabet CONSTANT TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_hex TEXT := replace(gen_random_uuid()::TEXT, '-', '');
  v_code TEXT := '';
  v_i INTEGER;
  v_byte INTEGER;
BEGIN
  -- Bytes 0..5 of UUIDv4 are 48 pure random bits; 256 is an exact multiple of 32 (unbiased)
  FOR v_i IN 0..5 LOOP
    v_byte := ('x' || substr(v_hex, v_i * 2 + 1, 2))::bit(8)::INTEGER;
    v_code := v_code || substr(v_alphabet, (v_byte % 32) + 1, 1);
  END LOOP;
  RETURN v_code;
END;
$$;

-- 1. Locked Sections Table (Admin-only via Supabase Dashboard / SQL Editor)
CREATE TABLE public.sections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  access_code TEXT NOT NULL UNIQUE DEFAULT public.generate_section_code()
    CHECK (access_code ~ '^[A-Z0-9]{6}$'),
  name TEXT NOT NULL CHECK (length(btrim(name, E' \t\n\r\f\v')) > 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Normalize access_code to uppercase & trim name on admin inserts/updates
CREATE OR REPLACE FUNCTION public.normalize_section_row()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.access_code IS NULL OR btrim(NEW.access_code) = '' THEN
    NEW.access_code := public.generate_section_code();
  ELSE
    NEW.access_code := upper(btrim(NEW.access_code));
  END IF;
  NEW.name := btrim(regexp_replace(COALESCE(NEW.name, ''), '[[:space:]]+', ' ', 'g'));
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sections_normalize
  BEFORE INSERT OR UPDATE ON public.sections
  FOR EACH ROW EXECUTE FUNCTION public.normalize_section_row();

-- 2. Section-Scoped Issue Clusters (No direct client access)
CREATE TABLE public.issue_clusters (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  section_id UUID NOT NULL REFERENCES public.sections(id) ON DELETE CASCADE,
  ticket_code TEXT NOT NULL UNIQUE DEFAULT ('AWZ-' || nextval('public.ticket_number_seq')::TEXT),
  title TEXT NOT NULL CHECK (length(btrim(title, E' \t\n\r\f\v')) > 0),
  summary TEXT NOT NULL CHECK (length(btrim(summary, E' \t\n\r\f\v')) > 0),
  category TEXT NOT NULL CHECK (
    category IN (
      'Water',
      'Electricity',
      'Sanitation',
      'Security',
      'Lift & Common Area',
      'Roads & Drainage',
      'Other'
    )
  ),
  location_tag TEXT NOT NULL CHECK (length(btrim(location_tag, E' \t\n\r\f\v')) > 0),
  urgency TEXT NOT NULL CHECK (urgency IN ('Low', 'Medium', 'High', 'Critical')),
  urgency_reason TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'Open' CHECK (
    status IN ('Open', 'In Progress', 'Resolved', 'Verified Fixed')
  ),
  resolution_note TEXT,
  report_count INTEGER NOT NULL DEFAULT 0 CHECK (report_count >= 0),
  resident_confirmations INTEGER NOT NULL DEFAULT 0 CHECK (resident_confirmations >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER SEQUENCE public.ticket_number_seq OWNED BY public.issue_clusters.ticket_code;

-- 3. Raw Dictated Reports (Admin-only readable; written via scoped RPC)
CREATE TABLE public.raw_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cluster_id UUID NOT NULL REFERENCES public.issue_clusters(id) ON DELETE CASCADE,
  resident_unit TEXT NOT NULL CHECK (length(btrim(resident_unit, E' \t\n\r\f\v')) > 0),
  raw_dictated_text TEXT NOT NULL CHECK (
    length(regexp_replace(raw_dictated_text, '[[:space:][:punct:]।॥]+', '', 'g')) > 0
  ),
  detected_language TEXT NOT NULL DEFAULT 'Other',
  english_translation TEXT NOT NULL,
  match_confidence DOUBLE PRECISION NOT NULL DEFAULT 0.0 CHECK (
    match_confidence >= 0.0 AND match_confidence <= 1.0
  ),
  logged_via_desk_mode BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_issue_clusters_section_status_updated
  ON public.issue_clusters (section_id, status, updated_at DESC);
CREATE INDEX idx_issue_clusters_section_updated
  ON public.issue_clusters (section_id, updated_at DESC);
CREATE INDEX idx_raw_reports_cluster_id
  ON public.raw_reports (cluster_id, created_at DESC);

-- Helper: Numeric severity ranking
CREATE OR REPLACE FUNCTION public.urgency_rank(p_urgency TEXT)
RETURNS INTEGER
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE p_urgency
    WHEN 'Critical' THEN 4
    WHEN 'High' THEN 3
    WHEN 'Medium' THEN 2
    ELSE 1
  END;
$$;

-- Trigger: Refresh updated_at on issue_clusters
CREATE OR REPLACE FUNCTION public.touch_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_issue_clusters_updated_at
  BEFORE UPDATE ON public.issue_clusters
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Trigger: Increment report_count & escalate urgency at thresholds (3 / 4 / 6)
CREATE OR REPLACE FUNCTION public.sync_cluster_on_raw_report()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  UPDATE public.issue_clusters
  SET
    report_count = report_count + 1,
    urgency = CASE
      WHEN report_count + 1 >= 3 AND urgency = 'Low' THEN 'Medium'
      WHEN report_count + 1 >= 4 AND urgency = 'Medium' THEN 'High'
      WHEN report_count + 1 >= 6 AND urgency = 'High' THEN 'Critical'
      ELSE urgency
    END,
    updated_at = NOW()
  WHERE id = NEW.cluster_id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_raw_reports_after_insert
  AFTER INSERT ON public.raw_reports
  FOR EACH ROW EXECUTE FUNCTION public.sync_cluster_on_raw_report();

-- Internal Helper: Validate 6-char access code (throttles invalid guesses)
CREATE OR REPLACE FUNCTION public.resolve_section_by_code(p_access_code TEXT)
RETURNS public.sections
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_code TEXT := upper(btrim(COALESCE(p_access_code, '')));
  v_section public.sections;
BEGIN
  IF v_code !~ '^[A-Z0-9]{6}$' THEN
    PERFORM pg_sleep(0.35);
    RAISE EXCEPTION 'Invalid 6-character access key';
  END IF;

  SELECT * INTO v_section
  FROM public.sections
  WHERE access_code = v_code
    AND is_active = TRUE;

  IF v_section.id IS NULL THEN
    PERFORM pg_sleep(0.35);
    RAISE EXCEPTION 'Access key not found or inactive';
  END IF;

  RETURN v_section;
END;
$$;

-- Scoped RPC 1: Verify key & list ONLY that section's tickets
CREATE OR REPLACE FUNCTION public.get_section_tickets(p_access_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_section public.sections;
  v_tickets JSONB;
BEGIN
  v_section := public.resolve_section_by_code(p_access_code);

  SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.updated_at DESC), '[]'::JSONB)
  INTO v_tickets
  FROM (
    SELECT
      id,
      ticket_code,
      title,
      summary,
      category,
      location_tag,
      urgency,
      urgency_reason,
      status,
      resolution_note,
      report_count,
      resident_confirmations,
      created_at,
      updated_at
    FROM public.issue_clusters
    WHERE section_id = v_section.id
    ORDER BY updated_at DESC
    LIMIT 100
  ) t;

  RETURN jsonb_build_object(
    'section', jsonb_build_object(
      'id', v_section.id,
      'name', v_section.name
    ),
    'tickets', v_tickets
  );
END;
$$;

-- Scoped RPC 2: Create or deduplicate a complaint strictly inside the key's section
CREATE OR REPLACE FUNCTION public.log_triaged_complaint(
  p_access_code TEXT,
  p_raw_dictated_text TEXT,
  p_resident_unit TEXT,
  p_detected_language TEXT,
  p_english_translation TEXT,
  p_title TEXT,
  p_summary TEXT,
  p_category TEXT,
  p_location_tag TEXT,
  p_urgency TEXT,
  p_urgency_reason TEXT,
  p_matched_cluster_id UUID DEFAULT NULL,
  p_match_confidence DOUBLE PRECISION DEFAULT 0.0,
  p_logged_via_desk_mode BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
  cluster_row JSONB,
  was_deduplicated BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_section public.sections;
  v_cluster_id UUID;
  v_deduped BOOLEAN := FALSE;
  v_cluster public.issue_clusters;
  v_clean_text TEXT := btrim(left(btrim(COALESCE(p_raw_dictated_text, ''), E' \t\n\r\f\v'), 4000), E' \t\n\r\f\v');
  v_clean_unit TEXT := COALESCE(NULLIF(trim(left(trim(regexp_replace(COALESCE(p_resident_unit, ''), '[[:space:]]+', ' ', 'g')), 80)), ''), 'General');
  v_clean_title TEXT := COALESCE(NULLIF(trim(left(trim(regexp_replace(COALESCE(p_title, ''), '[[:space:]]+', ' ', 'g')), 90)), ''), 'Community issue reported');
  v_clean_summary TEXT := COALESCE(NULLIF(trim(left(trim(regexp_replace(COALESCE(p_summary, ''), '[[:space:]]+', ' ', 'g')), 320)), ''), trim(left(regexp_replace(v_clean_text, '[[:space:]]+', ' ', 'g'), 200)));
  v_clean_location TEXT := COALESCE(NULLIF(trim(left(trim(regexp_replace(COALESCE(p_location_tag, ''), '[[:space:]]+', ' ', 'g')), 80)), ''), v_clean_unit);
  v_clean_reason TEXT := trim(left(trim(regexp_replace(COALESCE(p_urgency_reason, ''), '[[:space:]]+', ' ', 'g')), 160));
  v_clean_lang TEXT := COALESCE(NULLIF(trim(left(trim(regexp_replace(COALESCE(p_detected_language, ''), '[[:space:]]+', ' ', 'g')), 32)), ''), 'Other');
  v_clean_translation TEXT := COALESCE(NULLIF(btrim(left(btrim(COALESCE(p_english_translation, ''), E' \t\n\r\f\v'), 1000), E' \t\n\r\f\v'), ''), btrim(left(v_clean_text, 1000), E' \t\n\r\f\v'));
  v_clean_category TEXT := CASE
    WHEN p_category IN (
      'Water', 'Electricity', 'Sanitation', 'Security',
      'Lift & Common Area', 'Roads & Drainage', 'Other'
    ) THEN p_category
    ELSE 'Other'
  END;
  v_clean_urgency TEXT := CASE
    WHEN p_urgency IN ('Low', 'Medium', 'High', 'Critical') THEN p_urgency
    ELSE 'Medium'
  END;
  v_safe_confidence DOUBLE PRECISION := CASE
    WHEN p_match_confidence IS NULL
      OR p_match_confidence <> p_match_confidence
      OR p_match_confidence < 0.0
      OR p_match_confidence > 1.0 THEN 0.0
    ELSE p_match_confidence
  END;
BEGIN
  v_section := public.resolve_section_by_code(p_access_code);

  IF length(regexp_replace(v_clean_text, '[[:space:][:punct:]।॥]+', '', 'g')) = 0 THEN
    RAISE EXCEPTION 'raw_dictated_text must contain letters or numbers';
  END IF;

  IF p_matched_cluster_id IS NOT NULL THEN
    SELECT id INTO v_cluster_id
    FROM public.issue_clusters
    WHERE id = p_matched_cluster_id
      AND section_id = v_section.id
      AND status IN ('Open', 'In Progress')
    FOR UPDATE;

    IF v_cluster_id IS NOT NULL THEN
      v_deduped := TRUE;

      UPDATE public.issue_clusters
      SET
        urgency = v_clean_urgency,
        urgency_reason = CASE
          WHEN length(v_clean_reason) > 0 THEN v_clean_reason
          ELSE urgency_reason
        END
      WHERE id = v_cluster_id
        AND public.urgency_rank(v_clean_urgency) > public.urgency_rank(urgency);
    END IF;
  END IF;

  IF v_cluster_id IS NULL THEN
    INSERT INTO public.issue_clusters (
      section_id, title, summary, category, location_tag, urgency, urgency_reason
    )
    VALUES (
      v_section.id,
      v_clean_title,
      v_clean_summary,
      v_clean_category,
      v_clean_location,
      v_clean_urgency,
      v_clean_reason
    )
    RETURNING id INTO v_cluster_id;
  END IF;

  INSERT INTO public.raw_reports (
    cluster_id,
    resident_unit,
    raw_dictated_text,
    detected_language,
    english_translation,
    match_confidence,
    logged_via_desk_mode
  )
  VALUES (
    v_cluster_id,
    v_clean_unit,
    v_clean_text,
    v_clean_lang,
    v_clean_translation,
    CASE WHEN v_deduped THEN v_safe_confidence ELSE 0.0 END,
    COALESCE(p_logged_via_desk_mode, FALSE)
  );

  SELECT * INTO v_cluster FROM public.issue_clusters WHERE id = v_cluster_id;
  RETURN QUERY SELECT to_jsonb(v_cluster), v_deduped;
END;
$$;

-- Scoped RPC 3: Update status strictly inside the key's section
CREATE OR REPLACE FUNCTION public.update_cluster_status(
  p_access_code TEXT,
  p_cluster_id UUID,
  p_new_status TEXT,
  p_resolution_note TEXT DEFAULT NULL
)
RETURNS public.issue_clusters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_section public.sections;
  v_row public.issue_clusters;
  v_clean_note TEXT := NULLIF(trim(left(trim(regexp_replace(COALESCE(p_resolution_note, ''), '[[:space:]]+', ' ', 'g')), 320)), '');
BEGIN
  v_section := public.resolve_section_by_code(p_access_code);

  IF p_new_status = 'In Progress' THEN
    UPDATE public.issue_clusters
    SET
      status = 'In Progress',
      resolution_note = COALESCE(v_clean_note, resolution_note)
    WHERE id = p_cluster_id
      AND section_id = v_section.id
      AND status = 'Open'
    RETURNING * INTO v_row;
  ELSIF p_new_status = 'Resolved' THEN
    UPDATE public.issue_clusters
    SET
      status = 'Resolved',
      resolution_note = COALESCE(v_clean_note, resolution_note)
    WHERE id = p_cluster_id
      AND section_id = v_section.id
      AND status IN ('Open', 'In Progress')
    RETURNING * INTO v_row;
  ELSE
    RAISE EXCEPTION 'Invalid caretaker status transition: %', p_new_status;
  END IF;

  IF v_row.id IS NULL THEN
    RAISE EXCEPTION 'Ticket not found or already updated';
  END IF;

  RETURN v_row;
END;
$$;

-- Scoped RPC 4: Resident confirms fix or reopens strictly inside the key's section
CREATE OR REPLACE FUNCTION public.submit_resident_feedback(
  p_access_code TEXT,
  p_cluster_id UUID,
  p_is_fixed BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS public.issue_clusters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_section public.sections;
  v_row public.issue_clusters;
  v_clean_note TEXT := NULLIF(trim(left(trim(regexp_replace(COALESCE(p_note, ''), '[[:space:]]+', ' ', 'g')), 320)), '');
BEGIN
  v_section := public.resolve_section_by_code(p_access_code);

  IF p_is_fixed IS NULL THEN
    RAISE EXCEPTION 'p_is_fixed cannot be null';
  END IF;

  IF p_is_fixed THEN
    UPDATE public.issue_clusters
    SET
      resident_confirmations = resident_confirmations + 1,
      status = 'Verified Fixed',
      resolution_note = COALESCE(v_clean_note, resolution_note)
    WHERE id = p_cluster_id
      AND section_id = v_section.id
      AND status IN ('Resolved', 'Verified Fixed')
    RETURNING * INTO v_row;
  ELSE
    UPDATE public.issue_clusters
    SET
      status = 'Open',
      resident_confirmations = 0,
      resolution_note = COALESCE(v_clean_note, 'Reopened by resident')
    WHERE id = p_cluster_id
      AND section_id = v_section.id
      AND status IN ('Resolved', 'Verified Fixed')
    RETURNING * INTO v_row;
  END IF;

  IF v_row.id IS NULL THEN
    RAISE EXCEPTION 'Ticket not found or not eligible for resident feedback';
  END IF;

  RETURN v_row;
END;
$$;

-- =====================================================================
-- LOCKDOWN: ZERO DIRECT CLIENT TABLE ACCESS
-- Only you (logged into Supabase Dashboard as postgres) can read/edit
-- public.sections, public.issue_clusters, or public.raw_reports directly.
-- =====================================================================
ALTER TABLE public.sections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.issue_clusters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.raw_reports ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.sections FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.issue_clusters FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.raw_reports FROM PUBLIC, anon, authenticated;
REVOKE ALL ON SEQUENCE public.ticket_number_seq FROM PUBLIC, anon, authenticated;

-- Lock internal helpers
REVOKE ALL ON FUNCTION public.generate_section_code() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.resolve_section_by_code(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.normalize_section_row() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.touch_updated_at() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.sync_cluster_on_raw_report() FROM PUBLIC, anon, authenticated;

-- Grant ONLY the 4 scoped RPCs to clients
REVOKE ALL ON FUNCTION public.get_section_tickets(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_section_tickets(TEXT) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.update_cluster_status(
  TEXT, UUID, TEXT, TEXT
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_cluster_status(
  TEXT, UUID, TEXT, TEXT
) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.submit_resident_feedback(
  TEXT, UUID, BOOLEAN, TEXT
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_resident_feedback(
  TEXT, UUID, BOOLEAN, TEXT
) TO anon, authenticated;

-- =====================================================================
-- ADMIN EXAMPLES (Run in SQL Editor or use Table Editor -> sections):
--
-- Auto-generate secure 6-char keys:
--   INSERT INTO public.sections (name)
--   VALUES ('Block A'), ('Block B')
--   RETURNING name, access_code;
--
-- Or pick your own 6-char alphanumeric key:
--   INSERT INTO public.sections (name, access_code)
--   VALUES ('Ward 12', 'W12K9P');
--
-- Disable a key anytime (instantly revokes app access):
--   UPDATE public.sections SET is_active = FALSE WHERE access_code = 'W12K9P';
-- =====================================================================
