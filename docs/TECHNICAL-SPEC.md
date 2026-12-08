# Technical specification — Nordic local notebook client (`nordic.el`)

**Version:** 0.1 (draft for approval) · **Date:** 08.12.2026 · **Owner decision:** record the idea and the specification now, code later.

---

## 1. Vision

A **local-first research notebook** for scientists. The researcher writes an entire study in one place on their own machine — notes, sources, bibliography, figures, drafts. Nothing leaves the machine unless the researcher explicitly asks for a paid server service.

At publication time the notebook is imported into `nordiclab.app`, which renders a journal-ready article (`.tex`, `.docx`, `.pptx`) from the draft and returns it to the client. The server also supplies parsed articles (search/parse module) and shared team libraries.

The client is **free and open source**; monetisation happens only on the server through three modules: **Search**, **Publication**, **Team/Lab/Institution**.

## 2. Principles

1. Local data is the source of truth; the server is a service, not a storage owner.
2. Client-agnostic core: `nordic.el` (Doom Emacs) is the first adapter, not the architecture. Adapters for Obsidian, VS Code, Zotero and CLI can be added without changing the format.
3. No fabricated citations, affiliations, DOIs or results — every imported item records source, DOI/arXiv ID and fetch time.
4. Paid calls are explicit and cost-visible: the client shows the estimated credit cost before calling the server.
5. One billing system only — the existing Stripe/credits code in `nordiclab.app`.

## 3. Scope

### In scope

- Local vault format and note templates.
- Emacs module (`nordic.el`) for Doom Emacs with Org-mode.
- API contracts and server-side additions (entitlements, parser cache, job queue, organisations).
- Billing flow for the three modules.
- Team Git sync design (implementation backend to be chosen).

### Out of scope (for this specification)

- A new storefront website.
- Replacing the existing Tauri desktop wrapper (it remains a thin wrapper around the hosted web app).
- Offline AI inference implementation (only the interface/contract is defined; local Ollama remains a server-side env option).
- Actual code implementation.

## 4. Local vault format

```
~/nordic/
  projects/
    <study-slug>/
      manifest.json          # id, title, created/updated, template, linked org_id
      notes/
        index.org            # entry point, IMRaD structure
        literature.org
        protocols.org
      sources/
        <doi-or-arxiv-id>.pdf
        <doi-or-arxiv-id>.meta.json
      figures/
      library.bib
      draft/
        manuscript.org
        assets.json
      reviews/                # PI margin notes, stripped on publish
      .git/
  cache/
    parsed/<doi-or-arxiv-id>.json
  settings.json              # API base URL, token ref, credit warnings
```

- `.org` is the canonical editor format in Emacs; a Markdown adapter maps `notes/*.org` ↔ `*.md`.
- `manifest.json` is the only file the server needs to import a publication job.
- All paths are relative; vault can live in a Git repository (private) without exposing personal notes.

## 5. Modules and features

### 5.1 Core — free, local

- One project per study; all research material in one place.
- Templates: IMRaD, lab protocol, literature matrix, grant outline.
- `[[wikilinks]]` between notes and BibTeX citation keys; backlinks; local full-text search.
- DOI/arXiv/PDF drop-in → metadata + BibTeX stub + annotation page (no server call).
- Local cache of parsed articles: re-opening a cached article costs nothing.
- `confidential` flag per note/project: blocks any cloud call for that content.
- Reproducibility manifest: versions, data hashes, commands, timestamps.
- Lab-notebook mode: dated entries for PI review and grant reporting.

### 5.2 Search — paid, personal

- Calls the server `POST /api/parser/search` with `{q, sources, limit}` and an authenticated token.
- Server checks `parsed_articles` by DOI/arXiv ID; on a miss it calls `parser.nordiclab.app`, caches the PDF/text/BibTeX, then charges one search quota unit.
- Client displays sources, cache hits and remaining quota; it never silently repeats a paid lookup.

### 5.3 Publication — paid, per job or subscription

- `nordic/publish` packages `manifest.json` + selected notes + `library.bib` + figures into `POST /api/jobs`.
- Server returns `{job_id, poll_after_ms: 5000}`; Emacs polls `GET /api/jobs/:id` in a background timer (never blocks the UI).
- On success, `GET /api/jobs/:id/download` fetches `.tex`, `.docx` or `.pptx` into the project folder.
- Server renders with Pandoc and python-pptx; journal CSL styles and university templates come from `nordic-templates.json`.
- PI review notes under `reviews/` are stripped automatically on publish.

### 5.4 Team / Lab / Institution — B2B

- `organizations`, `organization_members`, `org_library`, `entitlements` on the server.
- Shared literature pool: one parsed article is visible to the whole lab without extra quota.
- Git-based team sync: `nordic/team-sync` runs `git pull --rebase` + `git push` in the background via Magit; conflicts open ediff/smerge.
- `pi_admin` / `researcher` / `student` roles; PI comments as structured blocks in `.org`.
- Domain auto-join only after DNS TXT or email-domain verification — never based on an unverified email suffix.
- Institution affiliation, grant numbers and logo templates injected at publication.

## 6. API contracts

### 6.1 Client ↔ `nordiclab.app`

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/api/auth/device/start` | `{scopes}` → `{device_code, verification_uri, user_code, expires_in}` |
| `POST` | `/api/auth/device/token` | `{device_code}` → `{token: "nk_live_…", user}` |
| `GET` | `/api/auth/me` | Existing; user + credits + verified state |
| `GET` | `/api/me/entitlements` | New: `{modules:{search,publish,team}, quota_used, quota_limit}` |
| `POST` | `/api/billing/checkout` | `{module, org_id?, seats?}` → `{url}` for `browse-url` |
| `POST` | `/api/parser/search` | `{q, sources, limit}` → `{results, cached, quota_remaining}` |
| `POST` | `/api/jobs` | `{type:"publish", format, draft, bib, figures, org_id?}` → `{job_id, poll_after_ms}` |
| `GET` | `/api/jobs/:id` | `{status, progress, result_url?, error?}` |
| `GET` | `/api/jobs/:id/download` | Rendered file |
| `GET` | `/api/orgs/:id/library` | Shared articles (RBAC) |
| `POST` | `/api/orgs/:id/invites` | Invite URL (`pi_admin` only) |

Existing endpoints reused as-is: `/api/store/:collection/:id`, `/api/templates`, `/api/keys`, `/api/plans`, `/api/webhook`.

### 6.2 `nordiclab.app` ↔ `parser.nordiclab.app`

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/internal/cache/check` | `{keys:[{doi?,arxiv_id?}]}` → hits |
| `POST` | `/internal/parse` | `{doi?,arxiv_id?,url?}` → `{article_id, title, raw_text, bibtex, pdf_key, source}` |
| `GET` | `/internal/health` | Worker status |

Internal auth: `Authorization: Bearer $PARSER_WORKER_TOKEN` (same pattern as `BIO_WORKER_TOKEN`), loopback/private network only. The parser returns raw text and metadata; **summaries are generated by `nordiclab.app`** so metering and cost stay in one place.

## 7. Server data additions

Reuse the SQL drafted in `ARCHITECTURE-INTEGRATION.md`: `entitlements`, `parsed_articles`, `jobs`, `organizations`, `organization_members`, `org_library`. Create them in the existing `ensureTables()` and versioned migrations — never a second database.

## 8. Security and privacy

- Tokens stored in Emacs `auth-source` / OS keyring, never in the vault or `.org` files.
- CORS allowlist already enforced server-side; keep it.
- `confidential` notes never leave the machine; enforce client-side before any request.
- Show credit estimate and require confirmation for every paid call.
- All server routes used by the client must be authenticated and RBAC-checked.
- Do not log note contents, tokens or licence keys on either side.

## 9. Implementation phases (after approval)

1. **Contracts + SQL** — finalise endpoints, tables and the vault manifest; no UI code.
2. **Local core** — vault skeleton, templates, wikilinks, BibTeX, offline cache, Git init.
3. **`nordic.el`** — Emacs module: notes, search, publish, billing buttons, team sync.
4. **Server additions** — device auth, entitlements, parser cache, job queue, renderer.
5. **Adapters** — Obsidian, VS Code, Zotero, CLI using the same core.
6. **QA** — lint, unit tests, live API tests with credit deduction, privacy audit.

## 10. Acceptance criteria

- A researcher can create a study locally, write notes with citations and work fully offline.
- A paid search returns cached results on the second request with zero extra charge.
- A publish job produces a journal-formatted file and deducts exactly one credit per chargeable action; failures are refunded.
- Team sync works with Git conflicts surfaced in Emacs, and PI comments are stripped from the published file.
- All server endpoints reject unauthenticated and under-entitled callers (verified by tests).

## 11. Open decisions

- Device-code login vs manual PAT for the first release.
- Git backend: GitHub organisation, Forgejo, or `git-shell` on the existing VPS.
- Domain verification method for institutions (DNS TXT vs invoice-backed approval).
- Publication formats for v1: `.tex + .bib` and `.docx` first; `.pptx` second.
- Whether the free core ships before or together with the paid modules.
