# LeadLit — Open-Source Research Knowledge Base

> A production-ready academic paper management system for PhD researchers studying leadership education, collaborative learning, and related fields. Built to survive the full PhD lifecycle: from first paper to final thesis.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Screenshots](#screenshots)
- [Quick Start](#quick-start)
- [Environment Variables](#environment-variables)
- [Full Setup Guide](#full-setup-guide)
- [Database Schema](#database-schema)
- [Backup & Recovery](#backup--recovery)
- [Export & Portability](#export--portability)
- [Contributing](#contributing)
- [License](#license)

---

## Overview

LeadLit is a self-hostable research database for managing academic papers at scale (500–1,000+ papers). It solves three problems every PhD student faces:

1. **Citation amnesia** — you read a paper, forget you read it, find it again, read it again.
2. **Synthesis paralysis** — you have 300 papers and no way to see patterns across them.
3. **Citation formatting hell** — manually formatting 80 references in APA the night before submission.

It is designed to be installed once and used for 3–5 years without data loss, performance degradation, or vendor lock-in.

---

## Features

### Core
- Upload PDFs and HTML pages; metadata extracted automatically via Grobid
- Structured paper records: bibliographic data, methodology, findings, researcher notes
- Leadership competency tagging taxonomy (Communication, Collaboration, Emotional Intelligence, Decision-Making, Adaptability, Systems Thinking)
- Play-based learning type taxonomy (Simulation, Role Play, Gamification, Improvisation, Experiential Learning)
- Collaboration format taxonomy (Pair, Small Group, Team-Based, Multi-Team)

### Duplicate Prevention (two-layer)
- **Hard block**: DOI UNIQUE constraint at database level — second insert rejected outright
- **Soft warning**: Trigram similarity (pg_trgm) on titles — 85%+ match shows inline warning before save

### Search & Performance
- Full-text search with PostgreSQL `tsvector` — indexed, not scanned
- All filter fields indexed (year, methodology, rating, tags via GIN index)
- Pagination: 25 rows per page, server-side
- Sub-20ms filter queries at 1,000 papers

### Citation Generator
- Formats: APA 7th, MLA 9th, Chicago 17th, Harvard
- Batch export selected papers
- Download as `.txt`, `.bib`, `.ris`
- Zotero-compatible RIS output

### Backup & Data Safety
- Automated weekly backup to local `/backups/` folder via cron script
- Manual "Export Full Library" button (JSON + CSV + BibTeX simultaneously)
- Soft deletes: records flagged `is_deleted = true`, restorable at any time
- `created_at` / `updated_at` timestamps on every record

### Synthesis View
- Distribution charts: competencies, play types, methodologies, collaboration formats
- Publication trend by year
- Pattern and gap auto-detection

---

## Architecture

```
┌─────────────────────────────────────────────────────┐
│                     Browser                         │
│         Next.js 14 (App Router, TypeScript)         │
│    React components · TanStack Query · Fuse.js      │
└───────────────────┬─────────────────────────────────┘
                    │ HTTPS / REST + Supabase JS SDK
┌───────────────────▼─────────────────────────────────┐
│              Supabase (Self-Hosted or Cloud)         │
│                                                     │
│  ┌──────────────┐  ┌──────────────┐  ┌───────────┐ │
│  │  PostgreSQL  │  │   Storage    │  │  Auth     │ │
│  │  (papers DB) │  │  (PDF files) │  │ (optional)│ │
│  └──────────────┘  └──────────────┘  └───────────┘ │
└───────────────────┬─────────────────────────────────┘
                    │
┌───────────────────▼─────────────────────────────────┐
│            Node.js / Express Backend                │
│   PDF ingestion · Grobid client · Backup cron      │
└─────────────────────────────────────────────────────┘
```

### Why this stack?

| Choice | Reason |
|--------|--------|
| **Next.js 14** | Full-stack React, single repo, easy deployment on Vercel or self-hosted |
| **Supabase** | Postgres with a developer-friendly API, free tier, self-hostable via Docker |
| **PostgreSQL** | ACID-compliant, `pg_trgm` for fuzzy matching, `tsvector` for full-text search, JSON support |
| **Grobid** | Best open-source PDF metadata extractor; runs as a local Docker service |
| **TypeScript** | Catches type errors at compile time — critical for data integrity in a long-lived research tool |

---

## Screenshots

**Library view** — filterable table of all papers with competency/play-type tags, rating, and pagination. Render time shown in header badge. Select rows for bulk citation export.

**Add paper** — manual entry form with live duplicate detection. DOI field checks exact match on blur; title field runs fuzzy check inline. Blocked duplicates show red banner; probable duplicates show amber warning with "Use existing / Override" options.

**Upload pipeline** — progress bar with staged steps: Extract → Parse → Deduplicate → Summarize → Tag suggest → Confirm. User reviews and edits before save.

**Citation generator** — two-panel layout: paper selector on left with search, formatted citations on right. Format selector + copy/download buttons.

**Synthesis view** — horizontal bar charts for all taxonomies, publication year trend, pattern/gap callout cards.

---

## Quick Start

Requires: Node.js 18+, Docker (for Supabase local or Grobid)

```bash
git clone https://github.com/YOUR_USERNAME/leadlit.git
cd leadlit

# Install all dependencies
npm install --workspaces

# Copy environment files
cp .env.example .env.local

# Start Supabase locally
npx supabase start

# Run database migrations
npx supabase db push

# Start the app
npm run dev
```

Open `http://localhost:3000`.

---

## Environment Variables

Create `.env.local` in the project root. Never commit this file.

```env
# Supabase
NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321
NEXT_PUBLIC_SUPABASE_ANON_KEY=your-anon-key-here
SUPABASE_SERVICE_ROLE_KEY=your-service-role-key-here

# Grobid (PDF parsing)
GROBID_URL=http://localhost:8070

# Backup
BACKUP_DIR=./backups
BACKUP_SCHEDULE="0 2 * * 0"   # Sundays at 2am

# Optional: OpenAI for AI summaries
OPENAI_API_KEY=sk-...
```

For Supabase Cloud, replace the URL and keys from your project dashboard at supabase.com.

---

## Full Setup Guide

See [docs/SETUP.md](docs/SETUP.md) for the complete step-by-step installation guide including:
- Installing Node.js and Docker
- Supabase local vs cloud setup
- Running Grobid for PDF parsing
- Environment configuration
- Running database migrations
- Starting the application
- Setting up automated backups
- Deployment to Vercel + Supabase Cloud

---

## Database Schema

See [database/migrations/001_initial_schema.sql](database/migrations/001_initial_schema.sql) for the complete schema.

Key tables: `papers`, `tags`, `paper_tags`, `paper_versions`, `backup_log`.

Key constraints:
- `doi` column: `UNIQUE` constraint — blocks duplicate DOIs at the database level
- `pg_trgm` index on `title` — powers fuzzy duplicate detection and fast LIKE queries
- `tsvector` column — powers full-text search across title, abstract, authors

---

## Backup & Recovery

### Automated backups
A cron script in `scripts/backup.js` runs weekly and writes three files to `./backups/`:
- `papers_YYYY-MM-DD.json` — full library as JSON
- `papers_YYYY-MM-DD.csv` — spreadsheet-compatible
- `papers_YYYY-MM-DD.bib` — BibTeX for Zotero/reference managers

### Manual export
Use the "Export Full Library" button in Settings to download all three formats simultaneously as a zip file.

### Restore from backup
```bash
node scripts/restore.js --file ./backups/papers_2024-11-10.json
```

### Soft delete recovery
Deleted papers are never purged — they are flagged `is_deleted = true`. To restore:
```bash
# In Supabase Studio or psql
UPDATE papers SET is_deleted = false WHERE id = 'your-paper-id';
```

---

## Export & Portability

LeadLit is designed to never trap your data:

- **RIS export** → import directly into Zotero, EndNote, Mendeley
- **BibTeX export** → import into any LaTeX workflow or reference manager
- **JSON export** → full fidelity backup; importable back into LeadLit
- **CSV export** → open in Excel, Google Sheets, R, Python

To import your LeadLit library into Zotero:
1. Export as `.ris` from the Citation Generator or Settings
2. In Zotero: File → Import → select the `.ris` file
3. All papers appear with correct metadata

---

## Contributing

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/your-feature`
3. Run tests: `npm test`
4. Submit a pull request with a description of changes

See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) for coding standards.

---

## License

MIT License — free to use, modify, and distribute.
If LeadLit helps your research, a citation or star on GitHub is appreciated.
