# Nordic.el

A free, local-first research notebook for Doom Emacs. Notes, PDFs, BibTeX, figures and drafts live in `~/nordic`; nothing leaves the machine unless you explicitly request a paid server service.

Status: **v0.1 — initial implementation, TЗ approved 08.12.2026**. Code is provided as-is; no macOS/Windows packaging yet.

## Install

Add the directory to `load-path` and require the package:

```elisp
(add-to-list 'load-path "/path/to/nordic-el")
(require 'nordic)
(nordic-mode 1)
```

In Doom Emacs, put this in `~/.doom.d/packages.el` (or `config.el`) and bind the leader keys you like. All commands are also available under `C-c n`.

## Commands

| Key | Command | Description |
|---|---|---|
| `C-c n c` | `nordic-create-project` | Create a study project with IMRaD template |
| `C-c n o` | `nordic-open-project` | Open a project's index note |
| `C-c n n` | `nordic-new-note` | New note from a template (imrad/protocol/literature/grant) |
| `C-c n s` | `nordic-search-notes` | Full-text search over local notes |
| `C-c n f` | `nordic-parse-search` | Literature search across arXiv, OpenAlex, PubMed, Europe PMC, Crossref; caches results locally |
| `C-c n F` | `nordic-parse-fulltext` | Fetch JATS XML by PMCID, LaTeX source link by arXiv ID or OA PDF link by DOI; saves a structured Org note |
| `C-c n l` | `nordic-login` | Sign in to nordiclab.app (stores a PAT via auth-source) |
| `C-c n b` | `nordic-billing` | Buy an article pack (20/50/100) via Stripe Checkout; credits are granted by the webhook |

Paid: uncached topic search and full-text retrieval (1 credit each). Free: cache hits and all local notebook import operations.
| `C-c n p` | `nordic-publish-current` | Submit a publication job (background polling) |
| `C-c n t` | `nordic-team-sync-current` | Git pull --rebase + push |
| `C-c n r` | `nordic-review-note-current` | Add a PI margin note (stripped on publish) |
| `C-c n T` | `nordic-template-new` | Create a note from one of 10 free starter templates |
| `C-c n P` | `nordic-premium-templates` | List locked premium templates and their modules |
| `C-c n U` | `nordic-university-preset-list` | List university formatting presets |
| `C-c n L` | `nordic-latin-template-list` | List Latin-aware free and premium templates |
| `C-c n C` | `nordic-template-catalog` | List premium templates hosted on nordiclab.app |
| `C-c n I` | `nordic-template-import` | Import a purchased template into the current study |

## Starter templates (free, Core)

Exactly ten free templates, bundled without updates: IEEE Paper, arXiv Preprint, Elsevier/Springer Article, Systematic Review, Grant Proposal, Thesis, Defense Slides, RFC/ADR, System Design Spec and Academic & Tech CV. Metadata lives in `templates/core.json` (id, name, audience, category, `i18n_key`, description, body) and is ready for translation into 16 languages — 15 modern ones plus Latin. Twenty-four premium templates are locked and linked to Search, Publication, Team or the Bio/Med & Classical pack; these receive updates and include the Clinical Case Report and Bio-Lab Microbiology Log. `presets/universities.json` stores formatting presets for Dublin/TCD-compatible, UCD, UCC, Oxford and ETH Zurich; no institutional logos are bundled. Six templates carry `latin_support: true` (Clinical Case Report, Bio-Lab Log, Pharma Protocol, Taxonomic Description, Astronomical Catalog, Critical Edition) and are filterable with `C-c n L`. `pricing.json` records the tier model: 350 free SEO templates, 100 single templates at EUR 9-14, 50 bundles at EUR 19-29, Pro Pass EUR 15/month or EUR 129/year, and a Lab license EUR 490-1490. Checkout is account-bound Stripe, never guest one-click. Free templates stay bundled for offline use; premium templates live at `nordiclab.app/api/template-store` and are imported with `C-c n I`. The first import of a template charges 1 credit; later imports of the same template are free.

## Vault layout

```
~/nordic/
  projects/<study>/
    manifest.json       id, title, confidentiality, job state
    notes/*.org         index, methods, literature, protocols
    sources/*.meta.json DOI/arXiv stubs
    figures/
    library.bib
    draft/manuscript.org
    reviews/notes.org   PI comments, never published
  cache/parsed/*.json   already-parsed articles (no repeat cost)
```

## Privacy and cost

- A `confidential` flag in `manifest.json` blocks publication to the cloud.
- Review blocks (`#+BEGIN_NORDIC_REVIEW` … `#+END_NORDIC_REVIEW`) are removed from the published draft.
- The client asks for confirmation before spending credits on a job.
- Cached articles are never fetched twice locally.

## API expectations

The client calls the contracts in `NORDIC-EL-TOR.md`: `/api/auth/*`, `/api/me/entitlements`, `/api/billing/checkout`, `/api/parser/search`, `/api/jobs`. Server-side additions (device auth, entitlements, parser cache, jobs) are part of a later phase; the client degrades gracefully when an endpoint is unavailable.

## Tests

```bash
emacs --batch -L . -l nordic-tests.el -f nordic-tests-run
```

The suite uses a temporary vault and a fake HTTP function — no network, no credits.

## Files

- `nordic.el` — entry point, commands, keymap
- `nordic-vault.el` — local vault, templates, links, cache, packaging
- `nordic-api.el` — HTTP/JSON layer and auth
- `nordic-publish.el` — job submission and polling
- `nordic-team.el` — Git/Magit sync and PI notes
- `nordic-tests.el` — ERT suite

## Author and licence

Aurora Ember Cyber Bio Lab. Licensed under the MIT License — see `LICENSE`.
