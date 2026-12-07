/// Marks a SQLite file as a dmarks database (`PRAGMA application_id`):
/// "dmrk" in ASCII.
const applicationId = 0x646d726b;

/// The schema, as the steps that build it: step `n` takes a database from
/// version `n` to `n + 1` (`PRAGMA user_version`). Steps are only ever
/// appended, never edited once released.
const migrations = <String>[_v1];

const _v1 = '''
CREATE TABLE bookmarks (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  url            TEXT    NOT NULL UNIQUE,
  title          TEXT    NOT NULL DEFAULT '',
  description    TEXT    NOT NULL DEFAULT '',
  to_read        INTEGER NOT NULL DEFAULT 0 CHECK (to_read IN (0, 1)),
  favorite       INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0, 1)),
  created_at     INTEGER NOT NULL,
  updated_at     INTEGER NOT NULL,
  deleted_at     INTEGER,
  checked_at     INTEGER,
  check_status   INTEGER,
  check_error    TEXT,
  check_failures INTEGER NOT NULL DEFAULT 0,
  invalid_at     INTEGER,
  redirect_url   TEXT
) STRICT;

CREATE TABLE tags (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE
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
''';
