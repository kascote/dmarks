# dmarks v1 — plan

A personal bookmarks manager that is the **source of truth** for bookmarks
across browsers. Browsers feed it (file imports, a bookmarklet); nothing is
written back to them. One CLI, `dmarks`, that also serves an embedded admin UI
on localhost. Rewrite of [kascote/dmarks](https://github.com/kascote/dmarks)
(v0), keeping its features, without drift.

## Status

Update this table as work lands; it is the first thing to read when resuming.

| Phase | State | Notes |
| --- | --- | --- |
| PoC | done | This directory, commit `b95d3c3` (local repo, not on GitHub) |
| 0 Repo and foundation | done (local) | D7 flow run locally, nothing pushed yet; to publish: `git push origin main refs/heads/v0 refs/tags/v0` |
| 1 Storage core | done (local) | Adds a thin `Bookmarks` service over `Store`; nothing pushed yet |
| 2 Import | done (local) | `dmarks import`; parsers in `lib/src/import/`, merge rules in `Bookmarks.import` |
| 3 CLI parity | done (local) | `add` `list` `show` `update` `delete` `restore` `purge` `tags` `validate` `backup`; fetch in `lib/src/fetch/` on `dart:io` `HttpClient` (not `package:http`); check rules in `lib/src/core/check.dart`, runs in `validator.dart` |
| 4 Server and API | done (local) | Routes in `lib/src/server/api.dart` (table in its doc comment); guard in `guard.dart`; query params, request bodies, `Stats`, `ApiError` in `packages/model`; `service` in `lib/src/service/launchd.dart` (label `local.dmarks`); every file location resolved in `lib/src/paths.dart` |
| 5 Admin UI | done (local) | State, API client, route and formatting in pure Dart (`ui/lib/src/{state,api,route,format,edit}.dart`, VM tests); views in `list_view` `editor` `tags_view` `shell` `keys` `app` (Chrome tests, fake server in `ui/test/support/`). `displayUrl`/`punycodeDecode` added to `packages/model`. Refinements Q5.6–Q5.8, Q5.10 at their starting points. Q5.1 built: `BookmarkSort.relevance` (score in `lib/src/db/query_sql.dart`), the default in the UI and `list` when there are words (not in the trash view) |
| 6 Bookmarklet | done (local) | `/add` popup = second entry point (`ui/web/add.{html,dart}`; logic in `ui/lib/src/add.dart`, view in `add_view.dart`); the static handler serves an extensionless path from its `.html`. Bookmarklet code in `bookmarklet.dart`, page as `?view=bookmarklet`. Tag input extracted from the editor into `tag_field.dart`. `BookmarkQuery.url` (D51). Reviewed on Firefox and Chrome; Safari still to try |

### Open questions

Each phase ends with an **Open questions** list; cross-cutting ones are in
[Open questions: cross-cutting](#open-questions-cross-cutting). IDs are stable
(`Q<phase>.<n>`, `QX.<n>` for cross-cutting) so they can be referenced across
sessions. Each one is `open`, `discussing` (with notes), or `decided`. When a
question is decided, add it to [Decisions](#decisions) and replace its
entry with `decided → D<n>`. A phase starts only when its questions are
decided; the cross-cutting ones must be decided before phase 1.

## Context: how we got here

- **Goal:** one executable that serves an embedded web UI (HTML/CSS/JS/SVG,
  like Go's `//go:embed`) on localhost, with a SQLite db as the only file
  outside it.
- **`package:data_assets` was ruled out.** It is the build-hook side of Dart's
  experimental asset system: it bundles files *next to* the executable, and
  standalone Dart has no runtime API to read them yet (sdk#54003). Embedding
  as generated Dart source is the approach that works today.
- **v0** (`kascote/dmarks`, last change March 2025): drift-based CLI with
  Firefox/HTML/Pinboard import (idempotent by cleaned URL), tags, soft delete,
  link validation. Unused for a while, no data worth migrating.
- **Why a rewrite and not an upgrade:** drift + `build_runner` is heavy for 3–5
  tables; v0 keeps logic inside CLI commands, so an HTTP API could not reuse
  it; and its config/db-path design needs replacing anyway. Raw `sqlite3` with
  SQL schema, `PRAGMA user_version` migrations and in-memory tests is enough.
- **SQLite comes bundled** (`package:sqlite3` 3.x default: pinned, checksummed
  build with FTS5), not the OS library. Consequence: `dart build cli` and a
  bundle folder instead of a single file from `dart compile exe`. Accepted.
- **Repo plan:** keep `kascote/dmarks`; branch + tag `v0` preserve the old
  code; new work on `main`.

## Starting point: the PoC

This directory began as a proof of concept (one commit, `b95d3c3`) that
proved the embedding approach end to end: a compiled binary, copied
elsewhere, served the page, the SVG, 304 revalidation and the API.

What it contains, and what carries over in task 0.2:

| Piece | What it does | Carries over |
| --- | --- | --- |
| `tool/embed.dart` | Turns `web/**` into `lib/src/assets.g.dart`: const map path → (content type, FNV-1a ETag, base64). Skips dotfiles. `--check` fails when stale. Writes `// dart format off` so the formatter leaves it alone. | Yes; its input becomes the compiled UI directory (D46) |
| `lib/src/assets.dart` | `AssetSource` interface; `EmbeddedAssets` (decodes on first request, caches); `DirectoryAssets` (reads disk per request, for `--web-dir` dev mode, rejects `..`/dotfiles). | Yes |
| `lib/src/static_handler.dart` | GET/HEAD only, `/` → `/index.html`, ETag + `cache-control: no-cache`, 304 on `If-None-Match`. | Yes |
| `lib/src/mime.dart`, `hash.dart` | Extension → content type; FNV-1a 64 formatted as two 32-bit halves (Dart ints are signed). | Yes |
| `lib/dmarks.dart` | `appHandler`: `/api/*` → API, rest → static. | Pattern only |
| `lib/src/api.dart`, `marks.dart` | In-memory `MarkStore` + `/api/info`, `/api/marks` CRUD via record-pattern `switch` routing. | No: replaced in phases 1 and 4 |
| `web/` | Minimal bookmarks page (add/list/delete, dark mode, SVG logo). | No: replaced by a Dart page in `ui/` (D46); CSS/SVG may be reused |
| `bin/dmarks.dart` | `--port`, `--host` (127.0.0.1), `--web-dir`, Ctrl-C shutdown. | Becomes the `serve` command |
| `tool/release.sh` | embed → format check → analyze → test → `dart compile exe`. | Switches to `dart build cli` + tarball (task 0.3) |
| `test/app_test.dart` | Index served, 304, 404, API add/list/delete/400. | Static-handler tests kept |

Lessons from building it: generated code must survive `dart format` (hence
the format-off marker); bind to loopback by default.

## Ground rules

- **Stack:** Dart ^3.14, `args`, `shelf`, `sqlite3` (bundled SQLite via hooks,
  not the OS copy), `html`, `http`. No code generation. The UI is Dart too,
  compiled with `dart compile js` (D46), on `package:web` + `observe` +
  `domkit`.
- **Workspace (D46, D47):** a pub workspace. Root package = the CLI/server;
  `packages/model` (pure Dart, shared by server, CLI and UI);
  `packages/observe`, `packages/domkit` (from regx); `ui/` (the web app).
- **Distribution:** `dart build cli` → a bundle folder (`bin/dmarks` +
  `lib/libsqlite3.*`); the web UI is embedded in the executable.
- **Layers:** `Store` (SQL) → `Bookmarks` (rules: import/merge, delete,
  tags) → thin adapters: CLI commands and the HTTP API. No logic in commands.
- **Every phase ends usable:** something to run and review, tests green,
  `dart analyze` clean, `dmetrics analyze lib bin` reviewed.
- **Old code ported, not copied blindly:** parsers, URL cleaner and page fetch
  come over with their tests; known v0 bugs (below) are fixed on the way.

## Phase 0 — Repo and foundation

Goal: the new skeleton lives on `kascote/dmarks` `main` and builds as a bundle.

1. **Repo.** Clone `kascote/dmarks`, create branch **and** tag `v0` at
   `f5d98aa`. On `main`, one commit replaces the tree with the new skeleton
   (history kept, no force-push).
2. **Skeleton.** Set up the workspace (D46): bring the PoC over (embed tool,
   static handler); copy `observe` and `domkit` from regx `5be105b` into
   `packages/` (origin noted in their READMEs) and bring them up to
   `very_good_analysis`; empty `packages/model`; `ui/` with a minimal Dart
   page replacing the PoC's JS one. `CommandRunner` with `serve` and
   `version` (`serve` loses the PoC's `--host` flag, D37). Lints
   (`very_good_analysis`) and dmetrics thresholds in `analysis_options.yaml`.
   `tool/check.sh`: compile UI → embed → format → analyze → tests (VM and
   Chrome). README.md stays a work-in-progress note; it is written for real
   at the end of v1.
3. **SQLite + bundle spike.** Add `sqlite3` 3.x; `tool/release.sh` runs
   `check.sh` (UI compiled with `-O2`), `dart build cli`, and tars the
   bundle. Verify the binary runs from another
   directory and through a symlink, and loads the bundled SQLite (check
   `sqlite_version()`, not the system one).
4. **Paths.** Database location: `--db` flag > `DMARKS_DB` env > default
   `~/.dmarks/dmarks.db` (directory created on first use). Open with WAL and
   `busy_timeout` so the CLI can run while `serve` is up.

**Review:** install the bundle, `dmarks serve`, see the minimal Dart page
(D46); the db file appears in `~/.dmarks/`.

### Open questions — phase 0

- **Q0.1 Where work continues** — decided → D7.
- **Q0.2 Platforms** — decided → D8.
- **Q0.3 Lints and dmetrics thresholds** — decided → D9.
- **Q0.4 Version source** — decided → D10.
- Note (not a question): the PoC `pubspec.yaml` has `sdk: ^3.10.0` and `lints`;
  task 0.2 moves it to `^3.14` and adds `very_good_analysis` (until then,
  `dart analyze` here cannot resolve the include in `analysis_options.yaml`).

## Phase 1 — Storage core

Goal: a tested data layer; no new commands yet.

1. **Schema + migrations.** `schema` as plain SQL (below), versioned with
   `PRAGMA user_version`; migrations are an ordered list run in a transaction.
   Foreign keys on. Before applying migrations to an existing db, copy it with
   `VACUUM INTO` to `~/.dmarks/backups/` (D11). A db whose `user_version` is
   newer than the binary knows is refused with a clear error (D42).
2. **Domain types**, in `packages/model` (pure Dart, no `dart:io`, no
   `sqlite3`: the UI imports it, D47). `Bookmark`, `Tag`, `BookmarkId`
   (extension type), `BookmarkQuery` (text, tags any/all, state: active |
   deleted | all, invalid, to-read, favorite, sort, limit/offset — D18, D19,
   D39). A query
   returns a page: the items plus the total matching count (D39).
   Rule violations are typed errors (`BookmarkExists` with id and deleted
   flag, `BookmarkNotFound`, `InvalidUrl`, …) that the CLI and the API map
   to their own output (D40).
3. **Store.** Bookmarks CRUD, soft delete / restore / purge, tag
   attach/detach/rename/delete, query → rows. Tests run against
   `sqlite3.openInMemory()`.
4. **URL identity.** Port `clean.dart` + tests; one function, `canonicalUrl`,
   used everywhere a URL enters the system (rules in D14, D15).
5. **Tag names.** One function, `normalizeTag`, used everywhere a tag enters
   the system (D17). Lives in `packages/model` so the UI uses the same rule.
6. **JSON.** The one serializer of D33 lives in `packages/model`; the API,
   `--json` and the UI all use it.

Schema v1 (D16):

```sql
CREATE TABLE bookmarks (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,   -- never reused (D20)
  url            TEXT    NOT NULL UNIQUE,             -- canonicalUrl (D14)
  title          TEXT    NOT NULL DEFAULT '',
  description    TEXT    NOT NULL DEFAULT '',
  to_read        INTEGER NOT NULL DEFAULT 0 CHECK (to_read IN (0, 1)),
  favorite       INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0, 1)),
  created_at     INTEGER NOT NULL,                    -- Unix ms, UTC
  updated_at     INTEGER NOT NULL,
  deleted_at     INTEGER,                             -- NULL = not deleted
  checked_at     INTEGER,                             -- last validate run
  check_status   INTEGER,                             -- last HTTP status
  check_error    TEXT,                                -- DNS / timeout / ...
  check_failures INTEGER NOT NULL DEFAULT 0,          -- consecutive (Q3.3)
  invalid_at     INTEGER,                             -- NULL = valid (D18)
  redirect_url   TEXT                                 -- suggested by validate (Q3.2)
) STRICT;

CREATE TABLE tags (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE                           -- normalizeTag (D17)
) STRICT;

CREATE TABLE bookmark_tags (
  bookmark_id INTEGER NOT NULL REFERENCES bookmarks(id) ON DELETE CASCADE,
  tag_id      INTEGER NOT NULL REFERENCES tags(id)      ON DELETE CASCADE,
  PRIMARY KEY (bookmark_id, tag_id)
) STRICT, WITHOUT ROWID;

CREATE INDEX bookmarks_created_at ON bookmarks(created_at);
CREATE INDEX bookmarks_deleted_at ON bookmarks(deleted_at);
CREATE INDEX bookmarks_to_read    ON bookmarks(to_read);
CREATE INDEX bookmarks_favorite   ON bookmarks(favorite);
CREATE INDEX bookmark_tags_tag    ON bookmark_tags(tag_id);
```

**Review:** read the schema and the tests; poke at a db with `sqlite3`
(timestamps: `datetime(created_at / 1000, 'unixepoch')`).

### Open questions — phase 1

- **Q1.1 Stored URL vs identity key** — decided → D14.
- **Q1.2 Accepted schemes** — decided → D15.
- **Q1.3 Column list** — decided → D16.
- **Q1.4 Tag normalization** — decided → D17.
- **Q1.5 `invalid` is not a state** — decided → D18.
- **Q1.6 Text search without FTS** — decided → D19.
- **Q1.7 ID reuse** — decided → D20.

## Phase 2 — Import

Goal: import every browser's export repeatedly without duplicates.

1. **Parsers.** Port Firefox JSON backup, Netscape HTML (Firefox/Chrome
   exports) and Pinboard JSON with their tests, onto one `ImportEntry` type
   whose folders are a `List<String>` (never a joined path). Field mapping and
   date conversion per D23, D24.
2. **Chrome `Bookmarks` JSON** parser (the profile file, no export needed).
3. **Import service.** One transaction per import. Per entry: new → insert;
   existing → merge (D26); soft-deleted → untouched (D25). Folders become tags
   (D21), browser root folders excluded by structure (D22). Bad entries are
   counted, a bad file aborts (D28). Returns a summary: added / merged /
   unchanged / skipped-deleted / skipped (scheme) / invalid, with the first few
   invalid URLs.
4. **`dmarks import <file> [--format] [--tag]`.** Format auto-detected when
   omitted (D27); prints the summary. Test: importing the same file twice gives
   `added = 0` the second time.

**Review:** import your real Firefox and Chrome exports, twice each.

### Open questions — phase 2

- **Q2.1 Nested folders → tags** — decided → D21.
- **Q2.2 Detecting root folders** — decided → D22.
- **Q2.3 Date units per source** — decided → D23.
- **Q2.4 Purge vs tombstone** — decided → D25.
- **Q2.5 Source-specific fields** — decided → D24.
- **Q2.6 Merge rules** — decided → D26.
- **Q2.7 Format detection** — decided → D27.
- **Q2.8 Bad entries vs bad files** — decided → D28.

## Phase 3 — CLI parity with v0

Goal: everything v0 could do, from the terminal.

1. **`add <url> [--tags] [--no-fetch]`.** Port `fetchWebpage` (D34): title,
   description, redirects per D30. Existing URL → report it instead of
   failing.
2. **`list` / `show <id>`.** Filters from `BookmarkQuery`, `--details`,
   `--json` (D33).
3. **`update <id>`** (url, title, description, to-read, favorite) and
   **`delete` / `restore` / `purge`** for one or more ids.
4. **`tags`**: list (with count filter), add/remove on bookmarks, rename,
   delete.
5. **`validate`.** Selection, concurrency and flags per D35; results
   classified per D31; redirects recorded/applied per D30; only fills empty
   title/description (D29).
6. **`backup [file]`** (D11). `VACUUM INTO` a consistent copy, safe while
   `serve` runs; default file `~/.dmarks/backups/dmarks-<timestamp>.db`.

All fetch/validate tests run against a local `HttpServer` fixture, never the
real network (D32).

**Review:** run the whole CLI against the db from phase 2.

### Open questions — phase 3

- **Q3.1 What `validate` may write** — decided → D29.
- **Q3.2 Redirects** — decided → D30.
- **Q3.3 Dead vs transient** — decided → D31.
- **Q3.4 Network in tests** — decided → D32.
- **Q3.5 One JSON shape** — decided → D33.
- **Q3.6 How a page is fetched** — decided → D34.
- **Q3.7 What a validate run checks** — decided → D35.

## Phase 4 — Server and API

Goal: `dmarks serve` exposes everything the UI will need.

1. **`serve`.** `--port` (8080), `--web-dir` (dev), `--open` (macOS `open`);
   always bound to loopback (D37); log per D42; clean shutdown. If the port
   is taken, say so (and that the service may be running) instead of the raw
   bind error.
2. **Read API.** `GET /api/bookmarks` (query params → `BookmarkQuery`,
   paging), `/api/bookmarks/<id>`, `/api/tags`, `/api/stats`.
3. **Write API.** Create / patch / delete / restore one bookmark; tag
   add/remove on a bookmark, rename, delete. Nothing else: import, validate,
   purge, backup and bulk operations are CLI-only (D38).
4. **Hardening.** Host allowlist, Origin check, JSON-only bodies, no state
   change on GET (D36); errors as `{"error": …}` with the codes in D40.
   Tested.
5. **`service install | uninstall | status`** (D12, D42). Writes a launchd
   agent plist in `~/Library/LaunchAgents/` pointing at the stable (symlink)
   path of the binary, with `--port`/`--db` passed through, `KeepAlive`, log
   in `~/.dmarks/`; loads/unloads it with `launchctl`. Re-running `install`
   restarts the agent (how an upgrade is picked up).

**Review:** exercise the API with curl and the tests; install the service and
check it survives a logout/login.

### Open questions — phase 4

- **Q4.1 Authentication** — decided → D36.
- **Q4.2 Non-loopback `--host`** — decided → D37.
- **Q4.3 API scope** — decided → D38.
- **Q4.4 Paging** — decided → D39.
- **Q4.5 Conflicts and error codes** — decided → D40.
- **Q4.6 API versioning** — decided → D41.
- **Q4.7 Service, log and upgrades** — decided → D42.

## Phase 5 — Admin UI

Goal: find, open and manage bookmarks from the browser (D13: opening comes
first, admin second). Dart on `package:web` with `observe` + `domkit`,
compiled with `dart compile js`, embedded at release (D46); talks to the API
through `packages/model` (D47). Page structure per D48, tests per D49.

1. **Shell + search.** Search as you type, served by the db through the API
   (no client-side copy of all bookmarks); keyboard first (`/` focuses search,
   arrows move, Enter opens); `?q=` in the page URL prefills the search, so a
   browser search keyword (`dm dart`) works. Tag filter, paging.
2. **Edit in place.** Title/description/URL, tags with autocomplete,
   to-read/favorite toggles, delete/restore.
3. **Views.** To-read, favorites, invalid, trash. A bookmark with a
   `redirect_url` shows the suggestion (read-only; applying it is CLI-only,
   D30, D38).
4. **Tags page.** Rename/delete tags. (Import stays in the CLI, D38.)

**Review:** day-to-day use for a while before phase 6.

### Open questions — phase 5

Rule for this phase: anything that changes the schema, the API or how the
application works is decided before building; pure UI behaviour is a
*refinement*, tuned once the UI works (starting points listed below).

- **Q5.1 Search ranking** — refinement. *Start:* when the query has text, a
  `relevance` sort (title 3, tag 2, URL/description 1, ties by created) as a
  new `BookmarkQuery.sort` value; until then D19's order.
  *Built:* scores summed over the words (URL and description 1 each).
- **Q5.2 Recording opens** — decided → D43.
- **Q5.3 Security headers and rendering** — decided → D44.
- **Q5.4 Endpoints the UI needs** — decided → D45.
- **Q5.5 Page structure** — decided → D48.
- **Q5.6 Search and paging behaviour** — refinement. *Start:* 150 ms
  debounce, stale requests aborted, empty query lists the view; "load more"
  appends the next page, "50 of 1,234" shown.
- **Q5.7 Keyboard map** — refinement. *Start:* `/` search, ↑/↓ move,
  `Enter` opens in a new tab (maybe), `Esc` clears, `e` edit, `d` delete.
  *Built:* also j/k, `o`, `f`, `t`, `r`. First use: feels a bit off; review
  after some day-to-day use.
- **Q5.8 Editing** — refinement. *Start:* to-read/favorite toggles in the
  row; a `<dialog>` with explicit save for the rest, PATCH of changed fields
  only; delete without confirm, with an "Undo" toast (restore); last write
  wins against the CLI.
- **Q5.9 UI tests** — decided → D49.
- **Q5.10 Display** — refinement. *Start:* IDN hosts decoded for display;
  `redirect_url` suggestion shown; no favicons (parked).
- **Q5.11 Reuse regx's `observe` + `domkit`** — decided → D46, D47.

## Phase 6 — Bookmarklet

Goal: save the current page from any browser in one click.

1. **`/add` popup page.** Opened by the bookmarklet with url, title and
   selected text; prefilled form; if the URL exists, shows the existing
   bookmark to edit its tags instead.
2. **Bookmarklet page** in the UI: generated for the running host/port, drag to
   the bookmarks bar, install notes per browser.
3. **Quick paths.** Enter saves and closes; a "read later" one-click variant.

**Review:** use it from Firefox and Chrome on sites with strict CSP.

### Open questions — phase 6

- **Q6.1 Server not running** — decided → D12 (the launchd service keeps it
  running).
- **Q6.2 One-click "read later"** — decided → D50.
- **Q6.3 Finding an existing URL** — decided → D51.

## Open questions: cross-cutting

- **QX.1 Backup / export in v1** — decided → D11.
- **QX.2 Run `serve` at login** — decided → D12.
- **QX.3 Role of the UI** — decided → D13.

## Parked (not in v1 unless we decide otherwise)

- Full-text search with FTS5 (the bundled SQLite has it).
- Export to Netscape HTML, to seed a fresh browser profile from dmarks.
- Provenance: which browser/import each bookmark came from.
- Favicons; read-time estimates (v0 had unused columns for both).
- Recording opens (`opened_at`, `open_count`) for a "recent" view and
  ranking (D43).
- JSON export (portable, diffable copy of the data).
- Firefox automatic backups (`.jsonlz4`, LZ4-compressed) imported straight from
  the profile; needs a small pure-Dart LZ4 decoder.
- Safari (not used): its HTML export and Reading List detection.
- Serving on the LAN (needs real authentication first, D37).
- Import and other bulk operations from the UI (D38).

## v0 bugs to fix on the way

- Config loaded with an un-awaited async call in the constructor; throws when
  `dmarks.yaml` exists. Db path relative to the working directory.
- One transaction per bookmark on import; statement logging always on.
- `ArgUtils.getBool` casts a flag's `bool` to `String` (`tags list -b` crashes).
- `list --tags` help says semicolons, code splits on commas; listing by
  several tags returns duplicates.
- `fetchWebpage` ignores `maxRedirects`; any exception becomes status 500;
  body always decoded as UTF-8 (non-UTF-8 pages throw); whole body downloaded
  even for PDFs/videos.
- `validate` overwrites title/description with the fetched ones and marks a
  bookmark invalid on transient errors; a redirect to an existing URL would
  violate `UNIQUE` once it exists.
- Importers: folder path joined with `/` then split again (a folder named
  `CI/CD` becomes two tags); HTML `ADD_DATE` read as microseconds (dates in
  1970) and a missing one crashes; a Firefox separator (typeCode 3) aborts the
  whole import; Firefox `tags`, HTML `TAGS` / `<DD>` and Pinboard `toread`
  ignored; Firefox root folders become tags.

## Decisions

1. **Tracking params:** strip only unambiguous ones (`utm_*`, `fbclid`,
   `gclid`, `msclkid`, `mc_cid`, …). v0's generic names (`ref`, `source`, `z`,
   `coupon`, `affiliate`, …) are dropped because they break real URLs.
2. **Fragments:** kept as part of the URL; `page#a` and `page#b` are different
   bookmarks (SPAs use fragments as routes).
3. **Import date tag:** none by default; only when `--tag` is given.
4. **Config file:** none. Flags + `DMARKS_DB` env; HTTP settings are constants
   until a need appears.
5. **Sync direction:** dmarks is the source of truth; no write-back to
   browsers.
6. **Old data:** none to migrate.
7. **Repo flow (Q0.1):** work stays in this directory. Verified: `f5d98aa` is
   the tip of `kascote/dmarks` `main` (only branch, no tags). Steps:
   1. `git tag poc main` (local only, never pushed). The local tip holds the
      PoC code (`b95d3c3`) plus PLAN.md, CLAUDE.md, `analysis_options.yaml`,
      `.claude/skills/` and the WIP README.
   2. Add `kascote/dmarks` as `origin`, fetch; push branch and tag `v0` at
      `f5d98aa`.
   3. `git switch -c skeleton origin/main`; replace the tree with the local
      one (`git rm -r .`, `git checkout poc -- .`); commit "Replace v0 with
      the new skeleton".
   4. `git branch -f main skeleton`; `git push origin main` (fast-forward, no
      force). The local PoC commits leave `main`; the `poc` tag keeps them.
   Tasks 0.2–0.4 follow as normal commits on `main`.
8. **Platforms (Q0.2):** macOS arm64 only for v1.
9. **Lints and metrics (Q0.3):** `very_good_analysis`; `analysis_options.yaml`
   holds only differences from it: page width 120, `unused_import` /
   `unused_local_variable` as errors, relative imports (`prefer_relative_imports`
   on, `always_use_package_imports` off), `avoid_annotating_with_dynamic` on,
   `public_member_api_docs` / `avoid_js_rounded_ints` /
   `lines_longer_than_80_chars` off. dmetrics thresholds (warn/fail):
   cyclomatic 10/20, cognitive 15/25, coupling 15/30. Consequences: CLI output
   goes through `stdout`/`stderr`, not `print`; every `catch` has an `on` type.
10. **Version (Q0.4):** `const version` in `lib/src/version.dart`, printed by
    `dmarks version`; `release.sh` fails if it differs from `pubspec.yaml`.
11. **Backups (QX.1):** `dmarks backup [file]` (phase 3) and an automatic copy
    before each migration (phase 1), both with SQLite `VACUUM INTO` into
    `~/.dmarks/backups/` by default. JSON and Netscape HTML export stay parked.
12. **Service (QX.2, Q6.1):** `dmarks service install | uninstall | status`
    manages a launchd agent (phase 4, task 5), so `serve` runs from login
    through the phase 5 trial and the bookmarklet always finds it.
13. **UI role (QX.3):** the UI is where bookmarks are found and opened first,
    managed second: search as you type, keyboard navigation, `?q=` URL for a
    browser search keyword. Search runs in the db through the API; the UI does
    not load all bookmarks into memory.
14. **URL identity (Q1.1):** one column, `bookmarks.url UNIQUE`, always
    holding `canonicalUrl(input)`; no separate key. Rules: lowercase scheme and
    host; IDN hosts stored as punycode (UI may decode for display); drop default
    port; empty path → `/`, other trailing slashes kept; `http`/`https` and
    `www` stay distinct; tracking params removed (D1); remaining params kept in
    original order, repeats included; fragment kept (D2). Fix v0 bugs on the
    way: rebuilding the query via `uri.queryParameters` (a map) drops repeated
    params; `_removeEmptyQueryParams` deletes every `?`, including in the
    fragment.
15. **Schemes (Q1.2):** only `http` and `https` (no `file:`). Anything else is
    "skipped" in an import summary and an error in `add`.
16. **Schema (Q1.3):** as written in phase 1. `STRICT` tables; text fields are
    `''`, never NULL; timestamps are integer Unix ms, UTC; validation columns
    exist from v1; v0's `favicon_url` / `read_time` dropped.
17. **Tags (Q1.4):** `normalizeTag`: trim, collapse inner whitespace, lowercase
    (Dart `toLowerCase`, Unicode-aware); spaces allowed, commas forbidden (CLI
    separator), empty rejected. One tag per folder level, so no `/` hierarchy.
18. **Invalid (Q1.5):** `BookmarkQuery.state` is `active | deleted | all`
    (default active); `invalid` is a separate optional filter. The UI's
    "invalid" view is `state: active, invalid: true`.
19. **Search (Q1.6):** split the text on whitespace; every word must match
    (AND) in title, URL, description or a tag name; case-insensitive `LIKE
    '%word%'` with `%`/`_` escaped (ASCII-only case folding accepted for v1).
    Sort: `created` (default, newest first), `updated`, `title`.
20. **IDs (Q1.7):** `INTEGER PRIMARY KEY AUTOINCREMENT`; purged ids are never
    reused.
21. **Folders → tags (Q2.1):** one tag per folder level, roots excluded,
    through `normalizeTag`: `Toolbar › Dev › Dart` → `dev`, `dart`. Generic
    folder tags are cleaned up afterwards with tag rename/delete.
22. **Root folders (Q2.2):** detected by structure, never by (localized) name:
    Firefox JSON GUIDs `root________`, `menu________`, `toolbar_____`,
    `unfiled_____`, `mobile______`; Chrome JSON `roots` keys `bookmark_bar`,
    `other`, `synced`; HTML top-level list and `<H3>` with
    `PERSONAL_TOOLBAR_FOLDER` or `UNFILED_BOOKMARKS_FOLDER`. Safari is not
    supported (not used).
23. **Dates (Q2.3):** each parser converts to integer Unix ms (D16): Firefox
    µs since 1970; Chrome µs since 1601, as a string; HTML `ADD_DATE` seconds;
    Pinboard ISO 8601. Missing or unparseable → now. A fixture test per source.
24. **Source fields (Q2.5):** Firefox `tags` (comma-separated) and HTML `TAGS`
    → tags, alongside folder tags; HTML `<DD>` → description; Pinboard `tags`
    (space-separated) → tags; Pinboard `toread: "yes"` → to-read. Ignored:
    separators, keywords (`SHORTCUTURL`, Firefox `keyword`), Pinboard `shared`,
    icons.
25. **Purge and deleted (Q2.4):** delete is how you say "not this": a
    soft-deleted row is the tombstone, and an import leaves it untouched (no tag
    merge), counted as skipped-deleted. Purge forgets completely: a later import
    of a browser that still has the URL brings it back. `purge` help says so. No
    separate tombstone table.
26. **Merge (Q2.6):** an import only adds, never overrides (D5): tags are a
    union; title/description filled only when empty; `created_at` is the
    earlier; to-read/favorite set only on insert, never by a merge. "Merged"
    only when a field or tag actually changed, and only then `updated_at`
    moves; otherwise "unchanged".
27. **Format detection (Q2.7):** `<!DOCTYPE NETSCAPE-Bookmark-file-1>` → HTML;
    JSON with `roots` → Chrome; JSON with a `guid`/`typeCode` root → Firefox;
    JSON array → Pinboard; else an error suggesting `--format`. `.jsonlz4`
    parked.
28. **Bad input (Q2.8):** an entry with a bad URL or a non-http(s) scheme is
    counted (invalid / skipped) and the import continues; a file that cannot be
    parsed aborts and rolls back. The summary lists the first few invalid URLs.
29. **Validate writes (Q3.1):** validate never overwrites title/description,
    only fills them when empty. `add` fills them on insert.
30. **Redirects (Q3.2):** `package:http` follows redirects silently and only
    exposes the final URL, so fetch sets `followRedirects = false` and follows
    hops itself (max 5). Only a chain of 301/308 ending in 200 is stored, as
    `redirect_url` (a suggestion); any 302/303/307 records nothing. Exception:
    an `http` → `https` upgrade on the same host and path is applied directly.
    `validate --apply-redirects` (CLI only, D38) applies suggestions: URL
    becomes `canonicalUrl(target)`; if the target already exists, the target
    survives with the union of tags and the earlier `created_at`, the source is
    soft-deleted (and so becomes a tombstone, D25). `add` uses the same rule.
31. **Result classes (Q3.3):** 2xx → ok, `check_failures` reset, `invalid_at`
    cleared (revived). 404/410 → dead, `invalid_at` set. DNS failure,
    connection refused/reset, TLS error, timeout, 5xx → one more failure,
    invalid after 3 in a row. 401/403/429 → unknown, only the status recorded,
    never counted (bot protection). If every check in the first batch fails at
    the network level, the run stops ("network looks down").
32. **Tests (Q3.4):** fetch/validate tests use a local `HttpServer` fixture
    (redirect chains, 404, slow responses, Latin-1 pages); never the real
    network.
33. **JSON (Q3.5):** one serializer for `--json` and the API; camelCase field
    names; timestamps as ISO 8601 UTC strings (integer ms stays inside the db).
34. **Fetch (Q3.6):** constants, no config (D4). `GET` only (no `HEAD`); stop
    reading after 1 MB; parse only `text/html` (other types count as alive, no
    title); charset from `Content-Type`, then `<meta charset>`, then UTF-8 with
    malformed bytes allowed; title from `<title>` then `og:title`, description
    from `meta[name=description]` then `og:description`; 10 s timeout for the
    whole request; browser-like User-Agent (personal, low-volume tool).
35. **Validate runs (Q3.7):** default: active bookmarks not checked in 30 days,
    oldest first, at most 200 per run. Flags: `--all`, `--tags`, `--invalid`,
    `--limit`, `--apply-redirects`, ids. 8 checks in parallel, at most 1 per
    host. Deleted bookmarks never checked. Output: summary (ok / dead / failing
    / unknown / redirects suggested); `--verbose` for one line per bookmark.
36. **Authentication (Q4.1):** none in v1. Local processes are trusted (they
    can read the db file anyway); websites are the threat, blocked by:
    `Host` must be `localhost`, `127.0.0.1` or `[::1]` with the bound port,
    on every request (DNS rebinding); a present `Origin` must be one of those
    origins, absent is allowed (curl); write bodies must be
    `Content-Type: application/json` (forms cannot send it without a
    preflight, and the server sends no CORS headers); no GET changes state.
    Violations → 403.
37. **Bind address (Q4.2):** no `--host` flag; `serve` binds loopback only
    (also `::1` if `localhost` resolving to IPv6 first proves a problem).
    LAN access parked until there is real auth.
38. **API scope (Q4.3):** the API serves the web UI only: simple CRUD on one
    bookmark at a time and on tags. Import, validate (and applying redirect
    suggestions; the UI only shows them), purge, backup and every bulk
    operation are CLI-only. All request bodies are JSON.
39. **Paging (Q4.4):** `limit`/`offset`, not cursors. The data is one user's
    (thousands of rows, offset cost is nil); offset works for every sort in
    D19 without composite cursors; the UI gets a total and can jump to a
    page; the shift when a row is added between pages is accepted. A query
    returns `{"items": [...], "total": n}`, the same envelope for the API and
    `list --json` (D33). Default limit 50, max 500.
40. **Errors (Q4.5):** the `Bookmarks` layer throws typed errors; CLI and API
    only map them. Adding an existing URL → `BookmarkExists` (id, and whether
    it is deleted, so the caller can offer restore) → 409. Changing a URL to
    one another bookmark has → 409, never an automatic merge (D30's merge is
    for redirects only). Codes: 400 bad input, 403 Host/Origin/content type,
    404 not found, 409 conflict.
41. **API versioning (Q4.6):** none; the UI is embedded in the same binary,
    so they cannot drift. No `/api/v1` prefix.
42. **Service, log, upgrades (Q4.7):** `service install` takes `--port` and
    `--db` and writes them into the plist; re-running it restarts the agent.
    `serve` reports a taken port in plain words. launchd never rotates its
    log, so the log carries startup, errors and non-2xx API requests only,
    not every static hit. A db with a newer `user_version` than the binary
    knows is refused at open (phase 1); a server that finds this exits and
    launchd restarts it with the new binary.
43. **Opens (Q5.2):** not recorded in v1 (no `opened_at`/`open_count`, no
    write on open). Parked; adding it later is one migration.
44. **Security headers (Q5.3):** static responses carry
    `Content-Security-Policy: default-src 'self'; frame-ancestors 'none'`,
    `X-Content-Type-Options: nosniff` and `Referrer-Policy: no-referrer` (an
    opened bookmark never sees `localhost:…/?q=…`). Page and fetched text is
    rendered only through `textContent`/attributes, never `innerHTML`. Part
    of phase 4's static handler, tested there.
45. **UI endpoints (Q5.4):** `GET /api/tags` returns every tag with its
    bookmark count (tags are few; the UI loads them all for autocomplete and
    the tags page, D13 is about bookmarks); `GET /api/stats` returns the
    counts per view (to-read, favorites, invalid, trash).
46. **UI stack (Q5.11):** the UI is Dart on `package:web`, using `observe`
    (signals) and `domkit` (DOM helpers, bindings, shortcuts), copied from
    regx (local repo, no remote, commit `5be105b`) into `packages/`. dmarks
    is their home from now on; if regx resumes it depends on these copies.
    They are brought up to `very_good_analysis` on arrival. regx's
    `worker_rpc`/`regex_*` stay there. Compiled with `dart compile js`
    directly (no `build_runner`/`webdev`); dev loop: a watch script
    recompiles on save and `dmarks serve --web-dir <ui build dir>` serves it.
    Release: compile (`-O2`) → embed → `dart build cli`. The compiled JS and
    `assets.g.dart` are build output, not committed (gitignored);
    `tool/check.sh` produces them, so a fresh clone runs it before
    `dart analyze`.
47. **Shared model (Q5.11):** `packages/model` is pure Dart (no `dart:io`,
    no `sqlite3`, no `package:web`): `Bookmark`, `Tag`, `BookmarkId`,
    `BookmarkQuery`, the page envelope (D39), the JSON serializer (D33),
    `normalizeTag` (D17), and the API error body. Server, CLI and UI all use
    it, so the API shape cannot drift from what the UI expects. The UI never
    depends on the root package (it would pull `sqlite3`'s native hooks).
48. **Page structure (Q5.5):** one page; its state lives in the URL query
    (`?q=&tag=&view=`): `replaceState` while typing, `pushState` on a view
    change, so Back works and views are bookmarkable. The phase 6 `/add`
    popup is a second entry point in `ui/` sharing the same libraries.
    Current Firefox and Chrome only.
49. **UI tests (Q5.9):** state and logic (signals, query ↔ URL, formatting)
    in VM tests; DOM behaviour in Chrome tests (`dart test -p chrome`, as
    regx does). The API is covered by the server's Dart tests. Chrome is
    needed to run the full suite.
50. **Read later (Q6.2):** `/add` never saves on load: any website can open
    it in a popup, so a URL flag that saved would let a site add bookmarks.
    The read-later bookmarklet opens the same form with to-read checked and
    Save focused: one Enter saves and closes. No token or other new state.
51. **URL lookup (Q6.3):** `BookmarkQuery.url` (`?url=` on `GET
    /api/bookmarks`): an exact match on `canonicalUrl(url)`, combined with
    the other filters; a URL that is not http(s) is a 400. The popup asks
    with `state=all`, so a bookmark in the trash is found and restored on
    save.
