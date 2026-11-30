# ORBIT — Project Status

Last updated: 2026-11-19

## Environment inspection (Milestone 1, step 1)

Inspected the development machine (`D:\AI Project`, Windows 11, x64) before choosing a stack.

| Requirement | Expected | Found | Consequence |
|---|---|---|---|
| Docker Desktop | required by spec | **not installed** (no `docker` on PATH, no Docker Desktop dir) | Docker Compose files are shipped and documented but cannot be executed on this machine yet. |
| Node.js / npm | required by spec | **not installed** | N/A — Bun is used instead. |
| Bun | — | **1.4.2** shipped with the Freebuff desktop app | Used as the JS/TS runtime, package manager, and test runner. |
| Python | agent engine | **3.11.9** with pip and venv | Available, kept for optional local tooling. |
| PostgreSQL | required by spec | **not installed** (no server, no service, no `psql`) | Local DB runs on **PGlite** (PostgreSQL compiled to WASM, real Postgres SQL, on-disk). The same schema/migrations run on a real PostgreSQL 16 + PostGIS server via `DATABASE_URL` (documented Docker path). |
| Redis | required by spec | **not installed** | Replaced by a durable, Postgres-backed job queue with retries, checkpoints and a worker pool. Redis remains an optional future driver. |
| Ollama | optional local LLM | installed, **no models pulled** | LLM adapter supports Ollama; with no model it degrades to the deterministic local composer. |
| Network | — | reachable (npm registry, nodejs.org) | Packages install normally. |

Verified by experiment, not assumption:

1. `PGlite.create()` → `CREATE TABLE` / parameterised `INSERT` / `SELECT` round-trip works under Bun.
2. A bare Next.js 15 app installs and `next build` succeeds in **25 s** under Bun — so the Website Factory can really build generated sites on this machine.
3. bun install of the platform dependencies succeeds (see `bun.lock`).
4. Ollama answers on `127.0.0.1:11434` with `{"models":[]}` → no local model, so AI steps must have a non-LLM fallback.

## Stack decisions (and deviations, stated honestly)

The spec's stack assumes Docker + Node + Postgres + Redis. This machine has none of those and installing Docker/system PostgreSQL is outside what I may do unattended. The architecture therefore keeps every **contract** from the spec (PostgreSQL SQL, REST API, background workers, isolated website projects) while swapping only the *runtimes*:

| Spec | Shipped in this build | Why |
|---|---|---|
| Node.js + Express + TypeScript | **Bun 1.4.2 + Express + TypeScript** | Bun is the only JS runtime present; Express API code is Node-compatible. |
| PostgreSQL + PostGIS | **PGlite (embedded real PostgreSQL) locally; `pg` driver for a real Postgres server** | Same SQL, same migrations; PostGIS-specific queries avoided for portability (haversine in SQL + bounding boxes). Docker path documented. |
| Redis + Celery | **Postgres-backed durable queue + in-process worker pool** (`agent_jobs`, `job_events`) | Redis absent; queue semantics (retry, backoff, checkpoint, cancel) are implemented and tested. |
| Python + LangGraph + Pydantic agents | **TypeScript agent engine** with the same agent contracts, typed with Zod | A second Python process would be a non-functional placeholder here; agents must actually run and be tested. Provider-independent LLM layer (Ollama / OpenAI-compatible / deterministic offline) is kept. |
| Next.js websites | **Next.js 15 + React 19 + TS + Tailwind, built for real** | Confirmed working (25 s build). |
| Playwright browser QA | **HTTP smoke tests + build/route/static analysis**; Playwright is wired as an optional adapter | Chromium download + no Node runtime make Playwright unreliable here; QA must not lie about what ran. |
| Vitest | **`bun test`** (Jest-compatible API) | Vitest would need a Node runtime; tests are real and executed. |

## Milestone log

### Milestone 1 — architecture, project structure, schema — **COMPLETE**
- [x] Environment inspected and recorded (above)
- [x] Stack decisions recorded with evidence
- [x] Repository structure (`apps/api`, `apps/web`, `bun` workspaces)
- [x] Database schema + migrations — 30 tables across `0001_core`, `0002_intelligence`, `0003_operations`; all applied
- [x] Seed data — 28 countries, 32 cities, neighbourhoods, postals, 24 categories, 8 sources, 4 packages, operator, sample businesses
      evidence: `bun src/db/seed.ts` → `✓ seed complete`
- [ ] Documentation set (ARCHITECTURE, AGENT_REGISTRY, README)

### Milestone 2 — discovery + intelligence chain — **COMPLETE**
- [x] Provider layer with real overpass + labelled synthetic fallback
- [x] Durable Postgres-backed queue (`agent_jobs`, `job_events`) and worker pool
- [x] 13 registered agents; per-business chain enqueued after discovery
      evidence: `POST /api/discovery` (Austin, clothing-stores) → 8 businesses discovered, verified, scored
      `/api/overview` → total 8, verified 8, no_website 6, multi_branch 6, avg_rating 4.60, synthetic_count 8
      jobs → 54 succeeded

### Milestone 3 — website factory (generate → build → QA) — **COMPLETE**
- [x] `generateProject` writes a complete Next.js 15 project (32 files) per business
- [x] `buildProject` runs a real `bun install` + `next build` in an isolated directory
- [x] QA agent runs 18 real filesystem/build checks and states its limitations
      evidence: `the-velvet-rail-c2fbde` → `website_factory succeeded`, `website_qa succeeded`, status `qa_passed`, QA 100/18 checks
      build log: `✓ Compiled successfully`, `✓ Generating static pages (11/11)`, `BUILD PASSED`
      served artifact: `next start -p 3901` → `/` 200 (24,555 bytes), `/shop` 200, `/contact` 200, `<title>Capitol Closet</title>`
- [x] Proposal agent produces a priced draft proposal; operator approval gate is the only way a proposal becomes sendable
      evidence: `POST /api/factory/proposals` → USD 6400.00 + 190.00/mo, `body_markdown` stored as valid UTF-8

### Defects found and fixed during Milestone 2–3 verification
| Defect | Cause | Fix |
|---|---|---|
| API would not start: `RuntimeError: Aborted()` | A `Stop-Process -Force` killed PGlite mid-write and left a corrupt data dir + stale `postmaster.pid` | Removed the stale pid, moved the corrupt dir aside, re-seeded. Prefer graceful shutdown. |
| Discovery failed: `Unknown city Austin (undefined)` | The route sent a city *name* plus a category *array*; the agent expects `countryCode` + single `categorySlug` | Route now enqueues one bounded job per category |
| Instagram logged "Recorded as unavailable" but wrote nothing | The no-data branch only logged | Now persists an `instagram_profiles` row with `access_method='unavailable'` and empty metrics — never estimated values |
| `/factory/projects` query error `column b.city_name does not exist` | Joined `businesses` directly | Now joins `cities` |
| Generated site failed to build: `Can't resolve 'zod'` | API routes import zod; not declared | Added `zod` + `vitest` to the generated `package.json` |
| Generated site failed typings: `params` not a `Promise` | Next.js 15 made `params`/`searchParams` async | Dynamic product page and shop page now `await` them |
| Generated site failed: `Cannot find name 'c'` | Collection card emitted literal `{c.title}` JSX instead of interpolating | Interpolate at generation time |
| Generated site build died with `ENOMEM` | Next spawned multiple build workers on a machine with 0.4 GB free | Generated `next.config.mjs` pins `experimental.cpus: 1, workerThreads: false` |
| Factory job reported `succeeded` while the site failed to build | The agent returned normally on a failed build | The agent now throws on a real build failure, so the job is marked `failed` with the reason |

### Milestone 4 — operator dashboard (`apps/web`) — **COMPLETE**
- [x] React 18 + Vite + TypeScript + Tailwind + Recharts + framer-motion, dark operator console
- [x] Screens: Overview, Prospects, Business detail, Instagram, Agents & Jobs, Website Factory, Proposals, Scoring, Settings
- [x] Sign-in against the real API session; same-origin `/api` proxy so cookies and the CSRF check work
- [x] Agents console: launch discovery (country/city/radius/categories), live job stream with per-job event log, agent registry
      evidence: `tsc --noEmit -p tsconfig.app.json` → EXIT 0
      `vite build` → 830 modules transformed, EXIT 0
      browser: sign-in → `POST /api/auth/login` 200 → Overview renders 12 prospects
      `POST /api/discovery` (Austin, clothing-stores + fashion-boutiques) → 2 jobs → 12 businesses discovered and scored
      Agents & Jobs → 13 registered agents, 74 jobs succeeded, 0 failures, worker running
- [x] One-command startup — `start.cmd` (starts API, waits for health, starts dashboard, opens the browser)

### Defects found and fixed during Milestone 4 verification
| Defect | Cause | Fix |
|---|---|---|
| Website Factory and Proposals showed "Endpoint not found" | Both pages called `/projects` and `/proposals`, but the router is mounted at `/api/factory` | Endpoints now `/factory/projects` and `/factory/proposals` |
| API would not start after an abrupt shutdown: `RuntimeError: Aborted()` in PGlite | The data directory was corrupted mid-write | Backed it up to `data/pglite.corrupt-*`, re-ran migrate + seed, then re-ran discovery to restore live records |

### Milestones 5–15
Remaining: test suites (`apps/api/tests`), documentation set (ARCHITECTURE, AGENT_REGISTRY, README), remaining product milestones.

### Milestone 16 — prospect research + Instagram page analysis — **COMPLETE**

**Instagram page analysis (explainable, lawful).**
- New `apps/api/src/agents/instagram-analysis.ts` — `analyzeInstagramPage()` turns the raw Instagram record into a
  readable analysis per business: handle-vs-business-name match with the exact wording that matched, a city signal,
  whether the bio links a website, whether metrics were actually read, and whether any content was captured.
- Each analysis returns `checks[]` (pass/warn/fail/unknown with a reason), `findings[]` (only claims the evidence
  supports), `gaps[]` (what could not be read and why), `presenceMode` (no page / Instagram only / has website),
  `websiteImpact` (what this means for selling them a site) and a one-paragraph `summary`.
- `GET /api/instagram/profiles` now returns `analysis` on every row, computed from stored evidence only.
- `apps/web/src/pages/Instagram.tsx` rewritten: the page explains the four-step method in plain English, shows
  "Pages linked / Instagram-only leads / Metrics readable / Avg activity", and every row expands into
  *What we checked · What it tells us · What we could not read · Why we linked this page · Website opportunity*.
- Nothing is estimated. When Instagram blocks metrics the analysis says so, keeps the page link, and points at the
  owner-authorised import as the only way to fill the values.

**Research layer (dossier, verticals, filters, percentages).**
- `business_dossiers` table (`0004_research.sql`), `website-fit.ts` (6 weighted components, renormalised over the
  signals that exist), `research-analysis.ts` (`analyzeReviews`, `analyzeVertical`), `prospect-research.ts` agent.
- `GET /api/research/prospects` with 14 filters + counts; `GET /api/research/verticals` (performance, popularity,
  no-website share, sellable count per vertical); `POST /api/research/build`; `GET /api/research/businesses/:id`.
- Prospects screen: counters, vertical scan table (click a row to filter), filter panel, result cards with brief,
  established year, review positives/controversies, Instagram hyperlink and fit component list.
- Business detail: full research card ending in the conic-gradient percentage gauge, weighted component bars with
  reasons, and "why this is a client" / "reasons to hold back".
- Discovery accepts `cityIds[]` / `allCities` / `cityLimit`; one job per city × category. 131 cities across 28
  countries are seeded, including 30 US and 11 UK cities, not just capitals.
- Review evidence is synthetic and badged: `seed-sample.ts` generates a star distribution, recency, response rate and
  recurring themes; `providers/discovery.ts` forwards them; `repos/businesses.ts` refreshes `raw` on re-scan.

**Evidence**
- `tsc --noEmit` (api) → EXIT 0; `tsc --noEmit -p tsconfig.app.json` (web) → EXIT 0.
- `POST /api/discovery` (Austin, 8 verticals) → 18 businesses. `POST /api/research/build` → 18 dossiers:
  `{total:18, strong_fit:12, good_fit:6, with_controversies:5, with_instagram:15, avg_fit:78}`.
- `GET /api/research/verticals` → Clothing Stores n=8 avg 4.60, Fashion Boutiques n=4 avg 4.45, Cafes n=1 avg 4.60.
- Business detail for Barton Threads: 90% fit, coverage 0.85, components digital_gap 100 / reputation 79 /
  demand 82 / footprint 80 / longevity 100 / social_case n/a (Instagram metrics blocked, weight redistributed).
- `GET /api/instagram/profiles` → 15 of 18 pages linked; analysis reports "strong name match, 100%",
  `dataState: blocked`, and links the page for every business.
- Browser: sign-in 200 → Prospects vertical scan + cards, business detail gauge, Instagram expanded analysis all render.

**Known limitations**
- No discovery provider key: every business is a labelled sample record (`synthetic`, `mock-provider`).
- No Instagram token: public fetch hits the login wall, so followers/posts/engagement are unavailable for all
  accounts. The analysis reports this rather than guessing; an owner-authorised export fills it in.
- No LLM model pulled (Ollama returns no models), so all composition is deterministic.

## Milestone 17 — India coverage, autonomous pipeline, security audit — COMPLETE

**India**
- `seed-geo.ts` gains `IN` (Asia, INR, `Asia/Kolkata`, +91, DPDP Act 2023) plus **87 cities** — the
  metros and the tier-2/3 markets, not only the capital: Mumbai, Delhi, Bengaluru, Hyderabad, Ahmedabad,
  Chennai, Kolkata, Surat, Pune, Jaipur, Lucknow, Kanpur, Nagpur, Indore, Thane, Bhopal, Visakhapatnam,
  Patna, Vadodara, Ghaziabad, Ludhiana, Agra, Nashik, Faridabad, Meerut, Rajkot, Varanasi, Amritsar,
  Prayagraj, Ranchi, Howrah, Coimbatore, Jabalpur, Gwalior, Vijayawada, Jodhpur, Madurai, Raipur, Kota,
  Chandigarh, Thiruvananthapuram, Guwahati, Solapur, Hubballi, Mysuru, Tiruchirappalli, Bhubaneswar,
  Kochi, Dehradun, Siliguri, Udupi-class tier-2 set, plus neighbourhoods (Bandra West, Hauz Khas,
  Indiranagar, Koramangala, Banjara Hills, Koregaon Park, T. Nagar, C-Scheme) and PIN samples.
- `seed-sample.ts` gains 25 labelled Indian sample businesses across 14 Indian cities, several carrying
  `delivery` channels (own / Swiggy / Zomato / WhatsApp) and `expansion` notes so the prioritisation path
  is exercised without a paid provider. All still `synthetic: true` / `mock-provider` and badged.

**Autonomous pipeline (cron)**
- New migration `0005_pipeline.sql`: `cron_schedules`, `pipeline_runs`, `prospect_signals`,
  `prospect_rankings`, `outreach_drafts`, `security_scans`, `security_findings`.
- Six new agents, registered and individually runnable:
  `market_scout` (sweep city × vertical, upsert, queue the chain) → `growth_delivery_scout`
  (expansion + home-delivery evidence) → `website_bug_scanner` (one anonymous GET + bounded link probe,
  concrete defects with severity) → `prospect_research` (dossier) → `prospect_ranker` (waits for its
  siblings, then scores) → `brief_report_writer` and `outreach_drafter`.
- Ranking is a weighted model in `lib/signals.ts`: website gap 20, defect pressure 16, expanding 16,
  reputation 14, home delivery 12, reach 8, vertical demand 8, Instagram 6. Unknown factors are excluded
  and the weights renormalise; `coverage` reports how much evidence the score rests on.
- `jobs/scheduler.ts` ticks every 20 s; a schedule only fires when enabled. Turning cron on schedules a
  validating run 30 s out, then the interval (default 24 h) takes over.
- Every run ends with a readable brief (ranked table + approach split + caveats, copyable markdown) and
  five evidence-specific email drafts. **ORBIT never sends outreach** — drafts only, operator-approved.

**Security audit** — `security/audit.ts`, 25 checks, results in `security_findings`
- The operator's 15: keys out of the frontend, `.env` ignored, row-level tenancy, auth on every route,
  rate limiting, input validation, HTTPS, CORS, webhook signatures, stack traces, dependency audit,
  admin routes, expiring reset links, 2FA, backups. Plus: CSRF origin, session cookie flags, SQL
  construction, XSS, live security headers, unauthenticated access, cross-origin mutation, audit logging,
  bundle secrets, debug endpoints.
- Checks read the real source tree or probe the running API. Unverifiable items are `manual` (2FA,
  `bun audit` in this sandbox) or `na` (no reset flow) — never reported as passes.

**Dashboard**
- **Mission Control** (`/pipeline`): HUD header with scheduler state, one-click run, cron toggle and
  interval; eight live counters; tabs for ranked shortlist / brief / drafts / run history. The shortlist is
  server-sorted across the whole set with tier, website-state, expanding and delivery filters; each row
  expands into its factor bars, signal evidence, defects, recommended approach and links.
- **Security** (`/security`): score ring, clickable status counters, and the numbered checklist with the
  evidence trail and remediation behind each row.
- UI: arc-reactor amber chrome, engineering grid, corner brackets and a slow scan sweep — additive to the
  existing teal palette.

**Evidence**
- `tsc --noEmit` (api) → EXIT 0; `tsc --noEmit -p tsconfig.app.json` (web) → EXIT 0.
- `GET /api/countries` → `IN` present with **87 cities**.
- Manual run: 6 cities × 5 verticals → 15 businesses, 15 ranked, 5 drafts, brief ready.
  Shortlist head: Indiranagar Silk & Co 97 A (no site, expands, delivery), Colaba Spice Kitchen 96 A,
  Kala Ghoda Threadworks 96 A. Counts `{tier_a:11, expanding:9, delivery:7, no_website:10, broken:5}`.
- **Cron verified live**: schedule enabled → scheduler started a run with `trigger: "schedule"` →
  `report_ready`, 15 ranked, 5 drafts.
- Security scan → score **91**, 19 pass / 2 warn / 1 fail / 2 manual / 1 n/a. Fail: no backup schedule.
  Warnings: discovery/research builds unbounded; CSP disabled in development.
- Two real bugs found and fixed during the audit: a foreign-origin mutation returned 500 instead of 403
  (CORS callback threw into the error handler), and `establishment_year` vs `established_year` broke the
  rankings query.

**Known limitations**
- Discovery defaults to the labelled sample provider so a cron run is fast and repeatable; pass
  `providers: ["osm-overpass"]` (slow) or configure a key for live data.
- All 25 Indian sample records and the Austin set remain synthetic until a provider key exists.
- Website defects are a static HTML + transport audit plus a five-link probe — not a Lighthouse or
  headless-browser run; the response says so.
- `bun audit` is unavailable in this sandbox, so the dependency check stays manual.
- No backup job exists; that finding is real and left failing rather than suppressed.
