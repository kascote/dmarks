import 'package:model/model.dart';
import 'package:sqlite3/sqlite3.dart';

import 'query_sql.dart';

/// The SQL behind bookmarks and tags. It trusts its input: URLs are already
/// canonical and tag names normalized (the `Bookmarks` service sees to
/// that). Typed errors come from here only where the database is what knows
/// (a missing id, a URL already taken).
///
/// Each method is atomic on its own; [transaction] groups several.
final class Store {
  new(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Database _db;
  final DateTime Function() _clock;

  static const _columns =
      'b.id, b.url, b.title, b.description, b.to_read, b.favorite, b.created_at, b.updated_at, b.deleted_at, '
      'b.checked_at, b.check_status, b.check_error, b.check_failures, b.invalid_at, b.redirect_url';

  /// Runs [body] in one transaction, rolled back if it throws. Nests: an
  /// inner call becomes a savepoint.
  ///
  /// Some errors (disk full, interrupt) make SQLite roll the whole
  /// transaction back by itself; the rollback here is then skipped, so the
  /// original error is the one that surfaces.
  T transaction<T>(T Function() body) {
    final outer = _db.autocommit;
    _db.execute(outer ? 'BEGIN IMMEDIATE' : 'SAVEPOINT nested');
    try {
      final result = body();
      _db.execute(outer ? 'COMMIT' : 'RELEASE nested');
      return result;
    } on Object {
      if (!_db.autocommit) _db.execute(outer ? 'ROLLBACK' : 'ROLLBACK TO nested; RELEASE nested');
      rethrow;
    }
  }

  /// Throws [BookmarkExists] when the URL is taken, deleted bookmarks
  /// included.
  Bookmark insert(NewBookmark draft) => transaction(() {
    _checkUrlFree(draft.url);
    final now = _now();
    _db.execute(
      'INSERT INTO bookmarks (url, title, description, to_read, favorite, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        draft.url,
        draft.title,
        draft.description,
        _bool(draft.toRead),
        _bool(draft.favorite),
        draft.createdAt?.millisecondsSinceEpoch ?? now,
        now,
      ],
    );
    final id = BookmarkId(_db.lastInsertRowId);
    _attach(id, draft.tags);
    return get(id);
  });

  Bookmark? find(BookmarkId id) => _one('WHERE b.id = ?', [id.value]);

  Bookmark? findByUrl(String url) => _one('WHERE b.url = ?', [url]);

  /// Throws [BookmarkNotFound].
  Bookmark get(BookmarkId id) => find(id) ?? (throw BookmarkNotFound(id));

  /// Applies [patch]. Nothing is written, and `updated_at` stays, when no
  /// field changes. A new URL clears the last validation result, which was
  /// about the old one. Throws [BookmarkNotFound], or [BookmarkExists] when
  /// another bookmark has the new URL.
  Bookmark update(BookmarkId id, BookmarkPatch patch) => transaction(() {
    final old = get(id);
    final url = patch.url ?? old.url;
    final next = (
      url,
      patch.title ?? old.title,
      patch.description ?? old.description,
      patch.toRead ?? old.toRead,
      patch.favorite ?? old.favorite,
    );
    if (next == (old.url, old.title, old.description, old.toRead, old.favorite)) return old;
    if (url != old.url) {
      _checkUrlFree(url);
      _clearCheck(id);
    }
    _db.execute(
      'UPDATE bookmarks SET url = ?, title = ?, description = ?, to_read = ?, favorite = ?, updated_at = ? '
      'WHERE id = ?',
      [next.$1, next.$2, next.$3, _bool(next.$4), _bool(next.$5), _now(), id.value],
    );
    return get(id);
  });

  /// What an import adds to an existing bookmark: sets [title],
  /// [description] and [createdAt] when given, adds [tags], and moves
  /// `updated_at`, in one write. The caller has checked that something
  /// changes. Throws [BookmarkNotFound].
  void merge(BookmarkId id, {String? title, String? description, DateTime? createdAt, List<String> tags = const []}) =>
      transaction(() {
        _db.execute(
          'UPDATE bookmarks SET title = coalesce(?, title), description = coalesce(?, description), '
          'created_at = coalesce(?, created_at), updated_at = ? WHERE id = ?',
          [title, description, createdAt?.millisecondsSinceEpoch, _now(), id.value],
        );
        if (_db.updatedRows == 0) throw BookmarkNotFound(id);
        _attach(id, tags);
      });

  /// Moves a bookmark to the trash ([deleted]) or back. Doing it twice
  /// changes nothing. Throws [BookmarkNotFound].
  Bookmark setDeleted(BookmarkId id, {required bool deleted}) => transaction(() {
    final old = get(id);
    if (old.isDeleted == deleted) return old;
    final now = _now();
    _db.execute('UPDATE bookmarks SET deleted_at = ?, updated_at = ? WHERE id = ?', [
      if (deleted) now else null,
      now,
      id.value,
    ]);
    return get(id);
  });

  /// Deletes a bookmark for good, and any tag left with no bookmark. Throws
  /// [BookmarkNotFound].
  void purge(BookmarkId id) => transaction(() {
    _db.execute('DELETE FROM bookmarks WHERE id = ?', [id.value]);
    if (_db.updatedRows == 0) throw BookmarkNotFound(id);
    _dropUnusedTags();
  });

  /// Adds tags, creating the ones that do not exist. `updated_at` moves
  /// only if the bookmark gained one. Throws [BookmarkNotFound].
  Bookmark addTags(BookmarkId id, List<String> names) => transaction(() {
    get(id);
    if (_attach(id, names)) _touch(id);
    return get(id);
  });

  /// Removes tags; a tag left with no bookmark is deleted. Names the
  /// bookmark does not have are ignored. Throws [BookmarkNotFound].
  Bookmark removeTags(BookmarkId id, List<String> names) => transaction(() {
    get(id);
    var changed = false;
    for (final name in names) {
      _db.execute('DELETE FROM bookmark_tags WHERE bookmark_id = ? AND tag_id = (SELECT id FROM tags WHERE name = ?)', [
        id.value,
        name,
      ]);
      changed |= _db.updatedRows > 0;
    }
    if (changed) {
      _touch(id);
      _dropUnusedTags();
    }
    return get(id);
  });

  /// Renames tag [from] to [to]. If [to] exists, the two merge: its
  /// bookmarks gain [to] and [from] is gone. Bookmarks' `updated_at` does
  /// not move: a tag's name is the tag's, not the bookmark's. Returns
  /// whether [from] was merged into an existing [to]. Throws [TagNotFound].
  bool renameTag(String from, String to) => transaction(() {
    final fromId = _tagId(from) ?? (throw TagNotFound(from));
    if (from == to) return false;
    final toId = _tagId(to);
    if (toId == null) {
      _db.execute('UPDATE tags SET name = ? WHERE id = ?', [to, fromId]);
      return false;
    }
    _db
      ..execute(
        'INSERT OR IGNORE INTO bookmark_tags (bookmark_id, tag_id) SELECT bookmark_id, ? FROM bookmark_tags '
        'WHERE tag_id = ?',
        [toId, fromId],
      )
      ..execute('DELETE FROM tags WHERE id = ?', [fromId]);
    return true;
  });

  /// Removes a tag from every bookmark. Throws [TagNotFound].
  void deleteTag(String name) => transaction(() {
    _db.execute('DELETE FROM tags WHERE name = ?', [name]);
    if (_db.updatedRows == 0) throw TagNotFound(name);
  });

  /// Writes a link check's result: when it ran (now), its [status] or [error], the count of [failures] in a row and the
  /// [redirect] suggestion. [invalid] `true` marks the bookmark invalid
  /// (keeping an earlier date), `false` clears it, `null` leaves it.
  /// `updated_at` does not move: a check is not an edit. Throws
  /// [BookmarkNotFound].
  void recordCheck(
    BookmarkId id, {
    required int failures,
    int? status,
    String? error,
    bool? invalid,
    String? redirect,
  }) {
    final now = _now();
    final mark = invalid == null ? null : _bool(invalid);
    _db.execute(
      'UPDATE bookmarks SET checked_at = ?, check_status = ?, check_error = ?, check_failures = ?, '
      'invalid_at = CASE ? WHEN 1 THEN coalesce(invalid_at, ?) WHEN 0 THEN NULL ELSE invalid_at END, '
      'redirect_url = ? WHERE id = ?',
      [now, status, error, failures, mark, now, redirect, id.value],
    );
    if (_db.updatedRows == 0) throw BookmarkNotFound(id);
  }

  /// The bookmarks [filter] matches (its sort, limit and offset aside) that
  /// were never checked or last checked before [checkedBefore]: never
  /// checked first, then the longest unchecked; at most [limit].
  List<Bookmark> toCheck(BookmarkQuery filter, {DateTime? checkedBefore, int? limit}) {
    final sql = QuerySql(filter);
    final args = [...sql.args];
    var where = sql.where;
    if (checkedBefore != null) {
      where = '${where.isEmpty ? 'WHERE' : '$where AND'} (b.checked_at IS NULL OR b.checked_at < ?)';
      args.add(checkedBefore.millisecondsSinceEpoch);
    }
    return _select('$where ORDER BY b.checked_at IS NOT NULL, b.checked_at, b.id LIMIT ?', [...args, limit ?? -1]);
  }

  /// Every tag, by name, with its count of active bookmarks. A tag only
  /// deleted bookmarks carry is listed with count 0.
  List<Tag> tags() => _read(() {
    final often = _oftenWith();
    return [
      for (final row in _db.select(
        'SELECT t.id, t.name, count(b.id) AS n, max(b.created_at) AS last FROM tags t '
        'LEFT JOIN bookmark_tags bt ON bt.tag_id = t.id '
        'LEFT JOIN bookmarks b ON b.id = bt.bookmark_id AND b.deleted_at IS NULL '
        'GROUP BY t.id ORDER BY t.name',
      ))
        Tag(
          row['name'] as String,
          row['n'] as int,
          lastUsed: _optionalDate(row['last'] as int?),
          oftenWith: often[row['id']] ?? const [],
        ),
    ];
  });

  /// For each tag id, the three tags most often on the same bookmarks (out
  /// of the trash), most shared first, then by name.
  Map<int, List<String>> _oftenWith() {
    final often = <int, List<String>>{};
    for (final row in _db.select(
      'SELECT tag, name FROM ('
      '  SELECT a.tag_id AS tag, t.name, '
      '    row_number() OVER (PARTITION BY a.tag_id ORDER BY count(*) DESC, t.name) AS r '
      '  FROM bookmark_tags a '
      '  JOIN bookmark_tags o ON o.bookmark_id = a.bookmark_id AND o.tag_id <> a.tag_id '
      '  JOIN bookmarks b ON b.id = a.bookmark_id AND b.deleted_at IS NULL '
      '  JOIN tags t ON t.id = o.tag_id '
      '  GROUP BY a.tag_id, o.tag_id '
      ') WHERE r <= 3 ORDER BY tag, r',
    )) {
      (often[row['tag'] as int] ??= []).add(row['name'] as String);
    }
    return often;
  }

  /// How many bookmarks each view has.
  Stats stats() {
    final row = _db
        .select(
          'SELECT count(*) FILTER (WHERE deleted_at IS NULL) AS active, '
          'count(*) FILTER (WHERE deleted_at IS NULL AND to_read = 1) AS to_read, '
          'count(*) FILTER (WHERE deleted_at IS NULL AND favorite = 1) AS favorites, '
          'count(*) FILTER (WHERE deleted_at IS NULL AND invalid_at IS NOT NULL) AS invalid, '
          'count(*) FILTER (WHERE deleted_at IS NOT NULL) AS trash, '
          'count(*) FILTER (WHERE deleted_at IS NULL AND id NOT IN (SELECT bookmark_id FROM bookmark_tags)) AS untagged '
          'FROM bookmarks',
        )
        .single;
    return Stats(
      active: row['active'] as int,
      toRead: row['to_read'] as int,
      favorites: row['favorites'] as int,
      invalid: row['invalid'] as int,
      trash: row['trash'] as int,
      untagged: row['untagged'] as int,
    );
  }

  /// One page of the bookmarks [query] matches, and how many match in all,
  /// read from one snapshot.
  Page<Bookmark> query(BookmarkQuery query) => _read(() {
    final sql = QuerySql(query);
    final total = _db.select('SELECT count(*) AS n FROM bookmarks b ${sql.where}', sql.args).single['n'] as int;
    final items = _select('${sql.where} ORDER BY ${sql.orderBy} LIMIT ? OFFSET ?', [
      ...sql.args,
      ...sql.orderArgs,
      query.limit,
      query.offset,
    ]);
    return Page(items, total);
  });

  /// Every bookmark [query] matches (its limit and offset do not count), in
  /// its order.
  List<BookmarkId> ids(BookmarkQuery query) {
    final sql = QuerySql(query);
    return [
      for (final row in _db.select('SELECT b.id FROM bookmarks b ${sql.where} ORDER BY ${sql.orderBy}', [
        ...sql.args,
        ...sql.orderArgs,
      ]))
        BookmarkId(row['id'] as int),
    ];
  }

  /// The tags on every bookmark [query] matches, each with how many of
  /// them have it, most first, then by name.
  List<Tag> tagsOf(BookmarkQuery query) {
    final sql = QuerySql(query);
    return [
      for (final row in _db.select(
        'SELECT t.name, count(*) AS n FROM bookmark_tags bt JOIN tags t ON t.id = bt.tag_id '
        'WHERE bt.bookmark_id IN (SELECT b.id FROM bookmarks b ${sql.where}) '
        'GROUP BY t.id ORDER BY n DESC, t.name',
        sql.args,
      ))
        Tag(row['name'] as String, row['n'] as int),
    ];
  }

  /// Like [transaction], but without taking the write lock.
  T _read<T>(T Function() body) {
    if (!_db.autocommit) return body();
    _db.execute('BEGIN');
    try {
      return body();
    } finally {
      if (!_db.autocommit) _db.execute('COMMIT');
    }
  }

  int _now() => _clock().millisecondsSinceEpoch;

  void _touch(BookmarkId id) => _db.execute('UPDATE bookmarks SET updated_at = ? WHERE id = ?', [_now(), id.value]);

  void _checkUrlFree(String url) {
    final taken = findByUrl(url);
    if (taken != null) throw BookmarkExists(taken.id, url, deleted: taken.isDeleted);
  }

  void _clearCheck(BookmarkId id) => _db.execute(
    'UPDATE bookmarks SET checked_at = NULL, check_status = NULL, check_error = NULL, check_failures = 0, '
    'invalid_at = NULL, redirect_url = NULL WHERE id = ?',
    [id.value],
  );

  int? _tagId(String name) => _db.select('SELECT id FROM tags WHERE name = ?', [name]).firstOrNull?['id'] as int?;

  /// Whether any tag was new to the bookmark.
  bool _attach(BookmarkId id, List<String> names) {
    var changed = false;
    for (final name in names) {
      _db
        ..execute('INSERT INTO tags (name) VALUES (?) ON CONFLICT (name) DO NOTHING', [name])
        ..execute('INSERT OR IGNORE INTO bookmark_tags (bookmark_id, tag_id) SELECT ?, id FROM tags WHERE name = ?', [
          id.value,
          name,
        ]);
      changed |= _db.updatedRows > 0;
    }
    return changed;
  }

  void _dropUnusedTags() =>
      _db.execute('DELETE FROM tags WHERE NOT EXISTS (SELECT 1 FROM bookmark_tags WHERE tag_id = tags.id)');

  Bookmark? _one(String where, List<Object?> args) => _select(where, args).firstOrNull;

  List<Bookmark> _select(String rest, List<Object?> args) {
    final rows = _db.select('SELECT $_columns FROM bookmarks b $rest', args);
    final tags = _tagsOf([for (final row in rows) row['id'] as int]);
    return [for (final row in rows) _bookmark(row, tags[row['id']] ?? const [])];
  }

  Map<int, List<String>> _tagsOf(List<int> ids) {
    if (ids.isEmpty) return const {};
    final marks = List.filled(ids.length, '?').join(', ');
    final rows = _db.select(
      'SELECT bt.bookmark_id AS id, t.name FROM bookmark_tags bt JOIN tags t ON t.id = bt.tag_id '
      'WHERE bt.bookmark_id IN ($marks) ORDER BY t.name',
      ids,
    );
    final byId = <int, List<String>>{};
    for (final row in rows) {
      (byId[row['id'] as int] ??= []).add(row['name'] as String);
    }
    return byId;
  }
}

Bookmark _bookmark(Row row, List<String> tags) => Bookmark(
  id: BookmarkId(row['id'] as int),
  url: row['url'] as String,
  title: row['title'] as String,
  description: row['description'] as String,
  tags: tags,
  toRead: row['to_read'] == 1,
  favorite: row['favorite'] == 1,
  createdAt: _date(row['created_at'] as int),
  updatedAt: _date(row['updated_at'] as int),
  deletedAt: _optionalDate(row['deleted_at'] as int?),
  checkedAt: _optionalDate(row['checked_at'] as int?),
  checkStatus: row['check_status'] as int?,
  checkError: row['check_error'] as String?,
  checkFailures: row['check_failures'] as int,
  invalidAt: _optionalDate(row['invalid_at'] as int?),
  redirectUrl: row['redirect_url'] as String?,
);

int _bool(bool value) => value ? 1 : 0;

DateTime _date(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

DateTime? _optionalDate(int? ms) => ms == null ? null : _date(ms);
