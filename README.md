# dmarks

A personal bookmarks manager: one place for the bookmarks of every browser.
Browsers feed it, through file imports and a bookmarklet, and nothing is
written back to them. One program, `dmarks`, is both a CLI and a server for a
web UI on localhost. All data lives in one SQLite file.

macOS on Apple silicon only, for now.

## Install

Build from source (Dart 3.14 or newer, Chrome for the UI tests):

    tool/release.sh

This runs every check and leaves `build/dmarks-<version>-macos-arm64.tar.gz`:
a folder holding `bin/dmarks` and the SQLite library it loads
(`lib/libsqlite3.dylib`). Keep the two together. Extract the folder anywhere
and symlink the binary into your `PATH`:

    tar -xzf build/dmarks-*-macos-arm64.tar.gz -C ~/Applications
    ln -sf ~/Applications/dmarks-*-macos-arm64/bin/dmarks ~/.local/bin/dmarks

The web UI is compiled into the binary; there is nothing else to install.

## Data

The database is `~/.dmarks/dmarks.db`, created on first use. Every command
takes `--db <file>` to use another one, or set `DMARKS_DB`. The CLI can run
while the server is up.

- `dmarks backup [file]` copies the database consistently, even while the
  server uses it, by default into `~/.dmarks/backups/`.
- A new version that changes the database's layout backs it up there first.
  An older binary refuses a database a newer one has upgraded.

## The web UI

    dmarks serve --open

serves the UI on <http://localhost:8080> (`--port` to change it). The server
only listens on this computer, and it refuses requests from other web pages.

To have it running at all times, install it as a launchd agent:

    dmarks service install     # start now and at every login
    dmarks service status
    dmarks service uninstall

`install` writes the port and the database in use into the agent. The server
logs start-up, errors and failed API requests to `~/.dmarks/dmarks.log`.

The UI is for finding and opening bookmarks first:

- Search as you type: each word must appear in the title, URL, description or
  a tag; the best matches come first (title, then tags, then URL and
  description).
- Views: all, to read, favorites, invalid (found dead by `validate`) and
  trash. Narrow any of them by tags from the sidebar: it lists the tags of
  the bookmarks shown, with their counts, and each one picked narrows the
  list to bookmarks that have it too. The list shows the first 50; a search
  or a tag narrows it, there is no paging. The page URL
  holds the search, the tags and the view, so a view can be bookmarked and
  Back works.
- Act on many at once: check bookmarks with their boxes (Shift-click for a
  range, `x` from the keyboard, Shift with `↑`/`↓` while moving), or check
  every one that matches, past the 50 shown. A bar then favorites them,
  marks them to read, moves them to the trash (with Undo) or changes their
  tags: put a tag on all of them, take one off all, or add a new one.
- Keyboard: `/` search, `↑`/`↓` or `j`/`k` move, `Enter` or `o` open, `e`
  edit, `f` favorite, `t` to read, `d` delete, `r` restore (in the trash),
  `x` check, `#` tags of the checked, `Esc` clear, `?` lists them all. They work wherever focus is, except
  while typing in a field; Tab reaches the list at its selected row.
- Edit a bookmark's title, description, URL and tags. The tags page is a
  table of every tag with its bookmarks, the tags most often with it and when
  it was last used, sortable by each; rename or delete a tag there, or check
  several to merge them into one name or delete them together. Above the
  table it lists tags that look alike (`tool` and `tools`, `js` and
  `javascript`, `node.js` and `nodejs`) with a button to merge each group,
  or to say they are not the same, which this browser remembers. A deleted
  bookmark can be brought back with Undo, or later from the trash.

**Search from the address bar.** `http://localhost:8080/?q=` followed by the
words opens the UI with that search. Add it to the browser as a search
engine or keyword, e.g. `dm`, with the URL `http://localhost:8080/?q=%s`;
then typing `dm dart` in the address bar searches dmarks.

## The bookmarklet

The UI's bookmarklet page has two buttons to drag to the browser's bookmarks
bar:

- **+ dmarks** opens a small window with the page's URL, title and
  selected text (as the description). Add tags and press Enter to save. If the
  page is bookmarked already, it shows that bookmark to edit instead, even if
  it is in the trash (saving restores it).
- **+ read later** opens the same window with "to read" checked and Save
  focused: one Enter saves it.

The window never saves on its own; a website cannot add a bookmark by opening
it. The server must be running (see `dmarks service install`).

## The CLI

`dmarks help <command>` describes each command and its options.

| Command | What it does |
| --- | --- |
| `import <file>` | Import a browser's bookmarks (below). |
| `add <url>` | Add a bookmark; fetches the page for its title and description (`--no-fetch` not to). `-t` tags, `-r` to read, `-f` favorite. |
| `list [words]` | List or search: `-t` tag, `--state active\|deleted\|all`, `--to-read`, `--favorite`, `--invalid`, `--sort`, `--limit`/`--offset`, `--details`, `--json`. |
| `show <id>` | Every field of a bookmark (`--json`). |
| `update <id>` | Change the URL, title, description, to-read or favorite. |
| `delete <id>...` | Move to the trash. |
| `restore <id>...` | Bring back from the trash. |
| `purge <id>...` | Forget for good. |
| `tags list\|add\|remove\|rename\|delete` | Manage tags. Renaming onto an existing tag merges the two. |
| `validate [<id>...]` | Check that bookmarks still work (below). |
| `backup [file]` | Copy the database. |
| `serve`, `service` | The web UI (above). |
| `version` | The dmarks and SQLite versions. |

### URLs

A URL is stored in one canonical form, and that is how a bookmark is
recognised again: the scheme and host are lowercased, a default port and
tracking parameters (`utm_*`, `fbclid`, `gclid`, …) are removed. Everything
else stays: `http` and `https`, `www.` or not, a trailing slash or a `#part`
make different bookmarks. Only `http` and `https` URLs are accepted.

Tags are lowercased, with spaces collapsed; a comma separates tags on the
command line.

### Importing

    dmarks import <file> [--format firefox|chrome|html|pinboard] [--tag <name>]

Reads a Firefox JSON backup, Chrome's `Bookmarks` file (from the profile
folder, no export needed), the HTML export of Firefox or Chrome, or a Pinboard
JSON export. The format is detected from the file.

- Each folder becomes a tag (`Dev › Dart` → `dev`, `dart`), except the
  browser's own root folders (toolbar, menu, other bookmarks…). Tags and
  descriptions in the file are kept too.
- Importing again only adds: new bookmarks, missing tags, an empty title or
  description, an earlier creation date. Nothing is overwritten, so the same
  file can be imported any number of times.
- A deleted bookmark (in the trash) is how you say "not this one": imports
  leave it there. A purged one is forgotten, and an import that still has it
  brings it back.
- A bad URL is counted and skipped; a file that cannot be read imports
  nothing.

### Validating

    dmarks validate

checks the bookmarks not checked in the last 30 days, at most 200 per run
(`--all`, `--tag`, `--invalid`, `--limit` or ids to choose others).

- A 404 or 410 marks a bookmark invalid. No answer or a server error does so
  after three runs in a row. A working page makes it valid again. 401, 403
  and 429 (bot protection) count for nothing.
- An empty title or description is filled from the page; nothing is
  overwritten.
- An `http` URL that moves to the same `https` one is updated. Other
  permanent redirects are recorded as a suggestion, shown in `show` and the
  UI; `--apply-redirects` moves the bookmarks to their new URLs.
- If no site in the first batch answers, the network looks down: the run
  stops and records nothing.

## Development

A pub workspace:

| Path | What |
| --- | --- |
| `bin/`, `lib/` | The CLI and server. |
| `packages/model` | Bookmark types, the query, URL and tag rules, the JSON shape. Pure Dart, shared by the server and the UI. |
| `packages/observe`, `packages/domkit`, `packages/router` | Signals, DOM helpers and client-side router. |
| `ui/` | The web UI, in Dart, compiled to JavaScript. |
| `tool/` | Build scripts. |

    tool/check.sh          # build the UI, embed it, format, analyze, test (VM and Chrome)

A fresh clone runs it once before `dart analyze`: the compiled UI and its
embedded copy (`lib/src/server/assets.g.dart`) are build output, not in git.

To work on the UI, rebuild it on save and serve it from disk:

    dart run tool/watch.dart
    dart run bin/dmarks.dart serve --web-dir build/ui --db /tmp/dmarks-dev.db

The old version, v0, is kept on the `v0` branch and tag.
