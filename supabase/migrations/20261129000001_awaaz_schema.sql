-- Awaaz: Wispr Flow-native Community Issue Schema (Consolidated v24)
-- Uses PostgreSQL 13+ core gen_random_uuid(); no extra extensions required.

-- Atomic sequence for human-readable ticket codes (AWZ-101, AWZ-102, ...)
CREATE SEQUENCE IF NOT EXISTS public.ticket_number_seq START WITH 101;

-- 1. Deduplicated Issue Clusters
CREATE TABLE IF NOT EXISTS public.issue_clusters (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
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

-- 2. Raw Dictated Reports (write-only for clients via RPC; not publicly readable)
CREATE TABLE IF NOT EXISTS public.raw_reports (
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

CREATE INDEX IF NOT EXISTS idx_issue_clusters_status_updated
  ON public.issue_clusters (status, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_raw_reports_cluster_id
  ON public.raw_reports (cluster_id, created_at DESC);

-- Helper: Numeric severity ranking for urgency upgrades on deduplication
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

-- Trigger: Refresh updated_at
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

DROP TRIGGER IF EXISTS trg_issue_clusters_updated_at ON public.issue_clusters;
CREATE TRIGGER trg_issue_clusters_updated_at
  BEFORE UPDATE ON public.issue_clusters
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Trigger: Increment report_count & escalate urgency at spaced thresholds (3 / 4 / 6)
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

DROP TRIGGER IF EXISTS trg_raw_reports_after_insert ON public.raw_reports;
CREATE TRIGGER trg_raw_reports_after_insert
  AFTER INSERT ON public.raw_reports
  FOR EACH ROW EXECUTE FUNCTION public.sync_cluster_on_raw_report();

-- Atomic RPC: Create or merge cluster + insert raw report in ONE transaction
CREATE OR REPLACE FUNCTION public.log_triaged_complaint(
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
  IF length(regexp_replace(v_clean_text, '[[:space:][:punct:]।॥]+', '', 'g')) = 0 THEN
    RAISE EXCEPTION 'raw_dictated_text must contain letters or numbers';
  END IF;

  IF p_matched_cluster_id IS NOT NULL THEN
    SELECT id INTO v_cluster_id
    FROM public.issue_clusters
    WHERE id = p_matched_cluster_id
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
      title, summary, category, location_tag, urgency, urgency_reason
    )
    VALUES (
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

-- Guarded RPC: Caretaker status progression (blocks direct client table tampering)
CREATE OR REPLACE FUNCTION public.update_cluster_status(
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
  v_row public.issue_clusters;
  v_clean_note TEXT := NULLIF(trim(left(trim(regexp_replace(COALESCE(p_resolution_note, ''), '[[:space:]]+', ' ', 'g')), 320)), '');
BEGIN
  IF p_new_status = 'In Progress' THEN
    UPDATE public.issue_clusters
    SET
      status = 'In Progress',
      resolution_note = COALESCE(v_clean_note, resolution_note)
    WHERE id = p_cluster_id
      AND status = 'Open'
    RETURNING * INTO v_row;
  ELSIF p_new_status = 'Resolved' THEN
    UPDATE public.issue_clusters
    SET
      status = 'Resolved',
      resolution_note = COALESCE(v_clean_note, resolution_note)
    WHERE id = p_cluster_id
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

-- Atomic RPC: Resident confirms fix or reopens a resolved/verified cluster
CREATE OR REPLACE FUNCTION public.submit_resident_feedback(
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
  v_row public.issue_clusters;
  v_clean_note TEXT := NULLIF(trim(left(trim(regexp_replace(COALESCE(p_note, ''), '[[:space:]]+', ' ', 'g')), 320)), '');
BEGIN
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
      AND status IN ('Resolved', 'Verified Fixed')
    RETURNING * INTO v_row;
  ELSE
    UPDATE public.issue_clusters
    SET
      status = 'Open',
      resident_confirmations = 0,
      resolution_note = COALESCE(v_clean_note, 'Reopened by resident')
    WHERE id = p_cluster_id
      AND status IN ('Resolved', 'Verified Fixed')
    RETURNING * INTO v_row;
  END IF;

  IF v_row.id IS NULL THEN
    RAISE EXCEPTION 'Cluster % not found or not eligible for resident feedback', p_cluster_id;
  END IF;

  RETURN v_row;
END;
$$;

-- Row Level Security:
--   issue_clusters: public read-only; all mutations go through atomic RPCs.
--   raw_reports: no public SELECT/INSERT/UPDATE (prevents scraping resident flat numbers & transcripts).
ALTER TABLE public.issue_clusters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.raw_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow read clusters" ON public.issue_clusters;
CREATE POLICY "Allow read clusters"
  ON public.issue_clusters FOR SELECT USING (true);

DROP POLICY IF EXISTS "Allow insert clusters" ON public.issue_clusters;
DROP POLICY IF EXISTS "Allow update clusters" ON public.issue_clusters;

DROP POLICY IF EXISTS "Allow read reports" ON public.raw_reports;
DROP POLICY IF EXISTS "Allow insert reports" ON public.raw_reports;

REVOKE ALL ON FUNCTION public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.log_triaged_complaint(
  TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, DOUBLE PRECISION, BOOLEAN
) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.update_cluster_status(
  UUID, TEXT, TEXT
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_cluster_status(
  UUID, TEXT, TEXT
) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.submit_resident_feedback(
  UUID, BOOLEAN, TEXT
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_resident_feedback(
  UUID, BOOLEAN, TEXT
) TO anon, authenticated;

-- Enable Realtime safely
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime'
  ) AND NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'issue_clusters'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.issue_clusters;
  END IF;
END $$;
