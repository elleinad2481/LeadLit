-- ============================================================
-- LeadLit Research Database — Initial Schema
-- Migration: 001_initial_schema.sql
-- PostgreSQL 15+
-- ============================================================

-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";      -- UUID generation
CREATE EXTENSION IF NOT EXISTS "pg_trgm";         -- Trigram similarity for fuzzy title matching
CREATE EXTENSION IF NOT EXISTS "unaccent";         -- Accent-insensitive search

-- ============================================================
-- ENUM TYPES
-- ============================================================

CREATE TYPE methodology_type AS ENUM (
  'Mixed Methods',
  'Qualitative',
  'Quantitative',
  'Systematic Review',
  'Meta-Analysis',
  'Case Study',
  'Action Research',
  'Experimental',
  'Survey',
  'Other'
);

CREATE TYPE paper_rating AS ENUM ('1', '2', '3', '4', '5');

-- ============================================================
-- TABLE: papers
-- Primary record for each academic paper
-- ============================================================

CREATE TABLE papers (
  -- Identity
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),

  -- Bibliographic (indexed for fast filtering)
  title           TEXT NOT NULL CHECK (char_length(title) >= 3),
  authors         TEXT NOT NULL,
  year            SMALLINT NOT NULL CHECK (year >= 1900 AND year <= 2100),
  journal         TEXT,
  volume          TEXT,
  issue           TEXT,
  pages           TEXT,

  -- Identifiers (DOI is unique — hard duplicate block)
  doi             TEXT UNIQUE,                             -- DB-level hard constraint
  url             TEXT,
  isbn            TEXT,

  -- File storage
  file_path       TEXT,                                    -- Supabase Storage path
  file_size_bytes BIGINT,

  -- Content understanding
  abstract        TEXT,
  core_question   TEXT,
  main_thesis     TEXT,
  theoretical_framework TEXT,
  methodology     methodology_type,
  sample_size     INTEGER,
  data_collection TEXT,

  -- Results
  key_findings    TEXT,
  key_statistics  TEXT,

  -- Researcher thinking
  relevance_notes TEXT,
  limitations     TEXT,
  future_research TEXT,
  personal_notes  TEXT,
  rating          paper_rating DEFAULT '3',
  relevance_score SMALLINT DEFAULT 3 CHECK (relevance_score BETWEEN 1 AND 5),

  -- Full-text search vector (auto-updated by trigger)
  search_vector   TSVECTOR,

  -- Soft delete & versioning
  is_deleted      BOOLEAN NOT NULL DEFAULT false,
  deleted_at      TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE papers IS 'Primary table for academic paper records. DOI column has UNIQUE constraint for hard duplicate prevention.';
COMMENT ON COLUMN papers.doi IS 'Digital Object Identifier. UNIQUE constraint blocks duplicate entries at DB level.';
COMMENT ON COLUMN papers.is_deleted IS 'Soft delete flag. Records are never physically removed; set this to true and deleted_at to NOW().';
COMMENT ON COLUMN papers.search_vector IS 'Auto-maintained tsvector for full-text search. Updated by trigger on INSERT/UPDATE.';

-- ============================================================
-- TABLE: tags
-- Controlled vocabulary for the three taxonomies
-- ============================================================

CREATE TABLE tags (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name        TEXT NOT NULL,
  category    TEXT NOT NULL CHECK (category IN (
                'leadership_competency',
                'play_based_type',
                'collaboration_type',
                'keyword'
              )),
  description TEXT,
  color_hex   TEXT DEFAULT '#888888',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (name, category)
);

COMMENT ON TABLE tags IS 'Controlled vocabulary tags. Category constrains which taxonomy each tag belongs to.';

-- ============================================================
-- TABLE: paper_tags
-- Many-to-many join between papers and tags
-- ============================================================

CREATE TABLE paper_tags (
  paper_id  UUID NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
  tag_id    UUID NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  added_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (paper_id, tag_id)
);

COMMENT ON TABLE paper_tags IS 'Many-to-many join table. Cascade delete ensures tags are removed when paper is deleted.';

-- ============================================================
-- TABLE: paper_versions
-- Immutable change history — every UPDATE writes here
-- ============================================================

CREATE TABLE paper_versions (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  paper_id    UUID NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
  version_num INTEGER NOT NULL,
  changed_by  TEXT,                              -- user email or 'system'
  changed_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  diff        JSONB NOT NULL,                    -- only changed fields, e.g. {"rating": {"from": "3", "to": "5"}}
  snapshot    JSONB NOT NULL                     -- full paper record at this point in time
);

CREATE INDEX idx_paper_versions_paper_id ON paper_versions(paper_id);

COMMENT ON TABLE paper_versions IS 'Immutable version history. Each UPDATE to papers writes a snapshot here via trigger.';

-- ============================================================
-- TABLE: backup_log
-- Audit log for all backup operations
-- ============================================================

CREATE TABLE backup_log (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  backup_type   TEXT NOT NULL CHECK (backup_type IN ('automated', 'manual')),
  formats       TEXT[] NOT NULL,                -- e.g. ARRAY['json','csv','bib']
  paper_count   INTEGER NOT NULL,
  file_path     TEXT,
  file_size_bytes BIGINT,
  status        TEXT NOT NULL CHECK (status IN ('success', 'failed')),
  error_message TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- INDEXES
-- ============================================================

-- B-tree indexes for exact-match filtering (fast ORDER BY, WHERE =)
CREATE INDEX idx_papers_year        ON papers(year)        WHERE is_deleted = false;
CREATE INDEX idx_papers_methodology ON papers(methodology) WHERE is_deleted = false;
CREATE INDEX idx_papers_rating      ON papers(rating)      WHERE is_deleted = false;
CREATE INDEX idx_papers_created_at  ON papers(created_at DESC) WHERE is_deleted = false;
CREATE INDEX idx_papers_updated_at  ON papers(updated_at DESC) WHERE is_deleted = false;

-- GIN index on search_vector for full-text search
CREATE INDEX idx_papers_search_vector ON papers USING GIN(search_vector);

-- GIN trigram index on title for fuzzy duplicate detection
-- Enables: SELECT * FROM papers WHERE similarity(title, $1) > 0.85
CREATE INDEX idx_papers_title_trgm ON papers USING GIN(title gin_trgm_ops);

-- GIN trigram index on authors for author search
CREATE INDEX idx_papers_authors_trgm ON papers USING GIN(authors gin_trgm_ops);

-- GIN index on paper_tags for fast tag lookups
CREATE INDEX idx_paper_tags_tag_id   ON paper_tags(tag_id);
CREATE INDEX idx_paper_tags_paper_id ON paper_tags(paper_id);

-- ============================================================
-- FUNCTION + TRIGGER: auto-update search_vector
-- Runs on every INSERT or UPDATE to papers
-- ============================================================

CREATE OR REPLACE FUNCTION update_search_vector()
RETURNS TRIGGER AS $$
BEGIN
  NEW.search_vector :=
    setweight(to_tsvector('english', coalesce(NEW.title, '')), 'A') ||
    setweight(to_tsvector('english', coalesce(NEW.authors, '')), 'B') ||
    setweight(to_tsvector('english', coalesce(NEW.abstract, '')), 'C') ||
    setweight(to_tsvector('english', coalesce(NEW.key_findings, '')), 'C') ||
    setweight(to_tsvector('english', coalesce(NEW.personal_notes, '')), 'D');
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_papers_search_vector
  BEFORE INSERT OR UPDATE ON papers
  FOR EACH ROW EXECUTE FUNCTION update_search_vector();

-- ============================================================
-- FUNCTION + TRIGGER: auto-update updated_at
-- ============================================================

CREATE OR REPLACE FUNCTION touch_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_papers_updated_at
  BEFORE UPDATE ON papers
  FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- ============================================================
-- FUNCTION + TRIGGER: write version snapshot on UPDATE
-- ============================================================

CREATE OR REPLACE FUNCTION write_paper_version()
RETURNS TRIGGER AS $$
DECLARE
  next_version INTEGER;
  diff_obj JSONB := '{}';
  old_row JSONB;
  new_row JSONB;
BEGIN
  SELECT COALESCE(MAX(version_num), 0) + 1
    INTO next_version
    FROM paper_versions
   WHERE paper_id = NEW.id;

  old_row := to_jsonb(OLD);
  new_row := to_jsonb(NEW);

  -- Build diff: only fields that changed
  SELECT jsonb_object_agg(
    key,
    jsonb_build_object('from', old_row->key, 'to', new_row->key)
  )
  INTO diff_obj
  FROM jsonb_object_keys(new_row) AS key
  WHERE new_row->key IS DISTINCT FROM old_row->key
    AND key NOT IN ('updated_at', 'search_vector');

  -- Only write if something meaningful changed
  IF diff_obj != '{}' THEN
    INSERT INTO paper_versions(paper_id, version_num, diff, snapshot)
    VALUES (NEW.id, next_version, diff_obj, old_row - 'search_vector');
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_papers_version
  AFTER UPDATE ON papers
  FOR EACH ROW EXECUTE FUNCTION write_paper_version();

-- ============================================================
-- VIEW: active_papers
-- Convenience view that hides soft-deleted records
-- All application queries should use this view, not papers directly
-- ============================================================

CREATE VIEW active_papers AS
  SELECT p.*,
         ARRAY(
           SELECT t.name FROM tags t
           JOIN paper_tags pt ON pt.tag_id = t.id
           WHERE pt.paper_id = p.id AND t.category = 'leadership_competency'
         ) AS leadership_competencies,
         ARRAY(
           SELECT t.name FROM tags t
           JOIN paper_tags pt ON pt.tag_id = t.id
           WHERE pt.paper_id = p.id AND t.category = 'play_based_type'
         ) AS play_based_types,
         ARRAY(
           SELECT t.name FROM tags t
           JOIN paper_tags pt ON pt.tag_id = t.id
           WHERE pt.paper_id = p.id AND t.category = 'collaboration_type'
         ) AS collaboration_types,
         ARRAY(
           SELECT t.name FROM tags t
           JOIN paper_tags pt ON pt.tag_id = t.id
           WHERE pt.paper_id = p.id AND t.category = 'keyword'
         ) AS keywords
    FROM papers p
   WHERE p.is_deleted = false;

COMMENT ON VIEW active_papers IS 'Primary application view. Excludes soft-deleted records and joins tag arrays.';

-- ============================================================
-- FUNCTION: fuzzy_duplicate_check(title, doi)
-- Returns matching papers with similarity score
-- Used by backend before INSERT to warn user
-- ============================================================

CREATE OR REPLACE FUNCTION fuzzy_duplicate_check(
  p_title TEXT,
  p_doi   TEXT DEFAULT NULL
)
RETURNS TABLE (
  paper_id    UUID,
  title       TEXT,
  authors     TEXT,
  year        SMALLINT,
  doi         TEXT,
  match_type  TEXT,
  similarity  FLOAT
) AS $$
BEGIN
  -- First: exact DOI match (hard block)
  IF p_doi IS NOT NULL AND p_doi != '' THEN
    RETURN QUERY
      SELECT p.id, p.title, p.authors, p.year, p.doi,
             'exact_doi'::TEXT,
             1.0::FLOAT
        FROM papers p
       WHERE p.doi = p_doi
         AND p.is_deleted = false;

    IF FOUND THEN RETURN; END IF;
  END IF;

  -- Second: trigram fuzzy title match (soft warning)
  RETURN QUERY
    SELECT p.id, p.title, p.authors, p.year, p.doi,
           'fuzzy_title'::TEXT,
           similarity(p.title, p_title)::FLOAT AS sim
      FROM papers p
     WHERE p.is_deleted = false
       AND similarity(p.title, p_title) > 0.75
     ORDER BY sim DESC
     LIMIT 5;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION fuzzy_duplicate_check IS 'Checks for duplicates before INSERT. Returns exact DOI matches (hard block) and fuzzy title matches (soft warning, threshold 0.75).';

-- ============================================================
-- SEED DATA: default tags
-- ============================================================

INSERT INTO tags (name, category, color_hex) VALUES
  -- Leadership Competencies
  ('Communication',        'leadership_competency', '#534AB7'),
  ('Collaboration',        'leadership_competency', '#534AB7'),
  ('Emotional Intelligence','leadership_competency','#534AB7'),
  ('Decision-Making',      'leadership_competency', '#534AB7'),
  ('Adaptability',         'leadership_competency', '#534AB7'),
  ('Systems Thinking',     'leadership_competency', '#534AB7'),

  -- Play-Based Types
  ('Simulation',           'play_based_type',       '#0F6E56'),
  ('Role Play',            'play_based_type',       '#0F6E56'),
  ('Gamification',         'play_based_type',       '#0F6E56'),
  ('Improvisation',        'play_based_type',       '#0F6E56'),
  ('Experiential Learning','play_based_type',       '#0F6E56'),

  -- Collaboration Types
  ('Pair',                 'collaboration_type',    '#854F0B'),
  ('Small Group',          'collaboration_type',    '#854F0B'),
  ('Team-Based',           'collaboration_type',    '#854F0B'),
  ('Multi-Team',           'collaboration_type',    '#854F0B');

-- ============================================================
-- ROW LEVEL SECURITY (optional, enable if using Supabase Auth)
-- ============================================================

-- ALTER TABLE papers ENABLE ROW LEVEL SECURITY;
-- CREATE POLICY "Users can read all papers" ON papers FOR SELECT USING (true);
-- CREATE POLICY "Users can insert papers" ON papers FOR INSERT WITH CHECK (true);
-- CREATE POLICY "Users can update own papers" ON papers FOR UPDATE USING (true);
