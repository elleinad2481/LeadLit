# LeadLit — Complete Setup Guide

This guide takes you from zero to a fully running LeadLit installation.
Estimated time: 20–30 minutes.

---

## Prerequisites

Install these before starting:

| Tool | Version | How to install |
|------|---------|----------------|
| Node.js | 18 or later | https://nodejs.org — download the LTS version |
| Docker Desktop | Latest | https://docker.com/products/docker-desktop |
| Git | Any | https://git-scm.com |

To verify your installations, open a terminal and run:
```bash
node --version    # should show v18.x.x or higher
docker --version  # should show Docker version 24.x.x or higher
git --version     # any version is fine
```

---

## Step 1 — Clone the repository

```bash
git clone https://github.com/YOUR_USERNAME/leadlit.git
cd leadlit
```

---

## Step 2 — Install dependencies

```bash
npm install --workspaces
```

This installs packages for both the frontend (Next.js) and backend (Express) in one command.

---

## Step 3 — Set up environment variables

```bash
cp .env.example .env.local
```

Open `.env.local` in a text editor. You will fill in the Supabase values in Step 4.

---

## Step 4 — Set up Supabase (database)

You have two options: **local** (everything on your machine, no internet needed) or **cloud** (hosted on supabase.com, accessible from any device). Start with local.

### Option A: Local Supabase (recommended for development)

Install the Supabase CLI:
```bash
npm install -g supabase
```

Start Supabase (this starts a local PostgreSQL database via Docker):
```bash
npx supabase start
```

Wait about 60 seconds. When it finishes, you will see output like:
```
API URL: http://localhost:54321
anon key: eyJhbGci...  ← copy this
service_role key: eyJhbGci...  ← copy this
```

Copy those values into `.env.local`:
```
NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321
NEXT_PUBLIC_SUPABASE_ANON_KEY=eyJhbGci...  (paste the anon key)
SUPABASE_SERVICE_ROLE_KEY=eyJhbGci...       (paste the service_role key)
```

### Option B: Supabase Cloud (for production / multi-device access)

1. Create a free account at https://supabase.com
2. Click "New project" and give it a name (e.g. "leadlit")
3. Wait for the project to provision (~2 minutes)
4. Go to: Project Settings → API
5. Copy the **Project URL** and **anon public** key into `.env.local`
6. Copy the **service_role** key (click the eye icon to reveal it) into `.env.local`

---

## Step 5 — Run database migrations

This creates all the tables, indexes, and seed data in PostgreSQL:

```bash
npx supabase db push
```

If using Supabase Cloud, use:
```bash
npx supabase db push --db-url "postgresql://postgres:YOUR_DB_PASSWORD@db.YOUR_PROJECT_REF.supabase.co:5432/postgres"
```

You can find your database URL in Supabase Dashboard → Project Settings → Database → Connection string.

To verify the migration worked, go to Supabase Studio:
- Local: http://localhost:54323
- Cloud: https://supabase.com/dashboard → your project → Table Editor

You should see tables: `papers`, `tags`, `paper_tags`, `paper_versions`, `backup_log`.

---

## Step 6 — Set up PDF parsing (optional)

LeadLit uses Grobid to extract metadata from uploaded PDFs.
If you skip this step, PDF upload will return empty metadata that you fill in manually.

```bash
docker run -t --rm -p 8070:8070 lfoppiano/grobid:0.8.0
```

Leave this running in a separate terminal window.

To verify Grobid is working:
```bash
curl http://localhost:8070/api/isalive
```
Should return: `true`

---

## Step 7 — Start the application

```bash
npm run dev
```

This starts both the frontend and backend simultaneously.

Open your browser to: **http://localhost:3000**

You should see the LeadLit library page.

---

## Step 8 — Set up automated backups

Backups run automatically every Sunday at 2am (configurable via `BACKUP_SCHEDULE` in `.env.local`).

To test a manual backup right now:
```bash
npm run backup
```

Check that files were created in `./backend/backups/`.

---

## Verification checklist

After setup, verify the following work:

- [ ] Library page loads at http://localhost:3000
- [ ] You can add a paper manually (Add Paper page)
- [ ] Duplicate detection shows a warning if you enter the same title twice
- [ ] Citation generator formats and downloads a `.bib` file
- [ ] Manual backup creates files in `./backend/backups/`

---

## Deploying to production

### Frontend → Vercel

1. Push your code to GitHub
2. Go to https://vercel.com and import your repository
3. Set environment variables in Vercel Dashboard → Settings → Environment Variables
4. Deploy

### Backend → Railway or Render

1. Connect your GitHub repo to Railway (https://railway.app) or Render (https://render.com)
2. Set environment variables in the platform dashboard
3. Set start command: `node src/server.js`
4. Deploy

### Database → Supabase Cloud

Already set up in Step 4B. Your data is hosted at supabase.com.

---

## Troubleshooting

**"Cannot connect to Supabase"**
→ Make sure `npx supabase start` is running (for local) or your `.env.local` has the correct cloud URL/keys.

**"PDF parsing failed"**
→ Grobid is probably not running. Start it with: `docker run -t --rm -p 8070:8070 lfoppiano/grobid:0.8.0`
→ Or set `GROBID_URL=` (empty) in `.env.local` to disable PDF parsing.

**"Port 3000 already in use"**
→ Another app is using port 3000. Either stop that app, or change the port in `frontend/package.json`: `"dev": "next dev -p 3001"`

**"Backup failed"**
→ Check that the `./backend/backups/` directory exists and is writable.
→ View the `backup_log` table in Supabase Studio for error details.

**Migration errors**
→ If `npx supabase db push` fails, try `npx supabase db reset` to start fresh (this wipes all data).
→ Check you have the correct Supabase connection URL.

---

## Updating LeadLit

```bash
git pull origin main
npm install --workspaces
npx supabase db push   # applies any new migrations
npm run dev
```

---

## Getting help

- Open an issue on GitHub: https://github.com/YOUR_USERNAME/leadlit/issues
- Check the docs folder for detailed feature guides
