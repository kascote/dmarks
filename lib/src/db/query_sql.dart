import 'package:model/model.dart';

/// The `WHERE` and `ORDER BY` of a bookmark query, over `bookmarks b`, with
/// its arguments. The URL must already be canonical and tag names
/// normalized.
final class QuerySql {
  new(BookmarkQuery query) : orderBy = _orderBy[query.sort]! {
    _state(query.state);
    if (query.url case final url?) {
      _conditions.add('b.url = ?');
      args.add(url);
    }
    _flag('b.invalid_at IS NOT NULL', query.invalid);
    _flag('b.to_read = 1', query.toRead);
    _flag('b.favorite = 1', query.favorite);
    query.words.forEach(_word);
    _tags(query.tags.toSet().toList(), query.tagMatch);
  }

  final String orderBy;
  final List<Object?> args = [];
  final List<String> _conditions = [];

  /// `WHERE …`, or empty when nothing filters.
  String get where => _conditions.isEmpty ? '' : 'WHERE ${_conditions.join(' AND ')}';

  static const Map<BookmarkSort, String> _orderBy = {
    BookmarkSort.created: 'b.created_at DESC, b.id DESC',
    BookmarkSort.updated: 'b.updated_at DESC, b.id DESC',
    BookmarkSort.title: "b.title = '', b.title COLLATE NOCASE, b.id",
  };

  static const _like = r"LIKE ? ESCAPE '\'";

  static const _tagIds = 'SELECT bt.bookmark_id FROM bookmark_tags bt JOIN tags t ON t.id = bt.tag_id';

  void _state(BookmarkState state) {
    switch (state) {
      case BookmarkState.active:
        _conditions.add('b.deleted_at IS NULL');
      case BookmarkState.deleted:
        _conditions.add('b.deleted_at IS NOT NULL');
      case BookmarkState.all:
        break;
    }
  }

  void _flag(String condition, bool? wanted) {
    if (wanted != null) _conditions.add(wanted ? condition : 'NOT ($condition)');
  }

  /// SQLite's `LIKE` ignores ASCII case. Tag names are stored lowercased, so
  /// their pattern is lowercased too, which also covers non-ASCII letters.
  void _word(String word) {
    final pattern = '%${_escapeLike(word)}%';
    _conditions.add(
      '(b.title $_like OR b.url $_like OR b.description $_like OR b.id IN ($_tagIds WHERE t.name $_like))',
    );
    args.addAll([pattern, pattern, pattern, pattern.toLowerCase()]);
  }

  void _tags(List<String> names, TagMatch match) {
    if (names.isEmpty) return;
    final marks = List.filled(names.length, '?').join(', ');
    final all = match == TagMatch.all ? ' GROUP BY bt.bookmark_id HAVING count(*) = ${names.length}' : '';
    _conditions.add('b.id IN ($_tagIds WHERE t.name IN ($marks)$all)');
    args.addAll(names);
  }
}

String _escapeLike(String text) => text.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');
