import 'package:model/model.dart';

/// The `WHERE` and `ORDER BY` of a bookmark query, over `bookmarks b`, with
/// their arguments. The URL must already be canonical and tag names
/// normalized.
final class QuerySql {
  new(BookmarkQuery query) {
    _order(query.sort, query.words);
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

  /// The `ORDER BY` terms, without the keywords; [orderArgs] fill its `?`s.
  late final String orderBy;

  /// The arguments of [where].
  final List<Object?> args = [];

  /// The arguments of [orderBy], which come after [args] in a statement.
  final List<Object?> orderArgs = [];
  final List<String> _conditions = [];

  /// `WHERE …`, or empty when nothing filters.
  String get where => _conditions.isEmpty ? '' : 'WHERE ${_conditions.join(' AND ')}';

  static const Map<BookmarkSort, String> _orderBy = {
    BookmarkSort.created: 'b.created_at DESC, b.id DESC',
    BookmarkSort.updated: 'b.updated_at DESC, b.id DESC',
    BookmarkSort.title: "b.title = '', b.title COLLATE NOCASE, b.id",
    BookmarkSort.relevance: 'b.created_at DESC, b.id DESC',
  };

  /// How well a bookmark matches one search word: 3 when the title has it,
  /// plus 2 when a tag does, plus 1 each for the URL and the description.
  static const _wordScore =
      '(b.title $_like) * 3 + '
      '(EXISTS ($_tagIds WHERE bt.bookmark_id = b.id AND t.name $_like)) * 2 + '
      '(b.url $_like) + (b.description $_like)';

  static const _like = r"LIKE ? ESCAPE '\'";

  static const _tagIds = 'SELECT bt.bookmark_id FROM bookmark_tags bt JOIN tags t ON t.id = bt.tag_id';

  /// [BookmarkSort.relevance] puts the highest sum of [_wordScore] over
  /// [words] first; ties, and a query without words, go newest first.
  void _order(BookmarkSort sort, List<String> words) {
    if (sort != BookmarkSort.relevance || words.isEmpty) {
      orderBy = _orderBy[sort]!;
      return;
    }
    orderBy = '${List.filled(words.length, '($_wordScore)').join(' + ')} DESC, ${_orderBy[sort]}';
    for (final word in words) {
      final pattern = '%${_escapeLike(word)}%';
      orderArgs.addAll([pattern, pattern.toLowerCase(), pattern, pattern]);
    }
  }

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
