/// Which bookmarks a query looks at: the trash is [deleted].
enum BookmarkState { active, deleted, all }

/// Whether a bookmark needs [any] of the query's tags or [all] of them.
enum TagMatch { any, all }

enum BookmarkSort {
  /// Newest first.
  created,

  /// Most recently changed first.
  updated,

  /// A to Z, case-insensitive; untitled last.
  title,
}

final _whitespace = RegExp(r'\s+');

/// What to list. Every filter narrows the result; a `null` flag means
/// "either".
final class BookmarkQuery {
  const new({
    this.text = '',
    this.tags = const [],
    this.tagMatch = TagMatch.any,
    this.state = BookmarkState.active,
    this.invalid,
    this.toRead,
    this.favorite,
    this.sort = BookmarkSort.created,
    this.limit = defaultLimit,
    this.offset = 0,
  });

  static const defaultLimit = 50;
  static const maxLimit = 500;

  /// Words, separated by whitespace; each one must appear (case-insensitive)
  /// in the title, URL, description or a tag name.
  final String text;
  final List<String> tags;
  final TagMatch tagMatch;
  final BookmarkState state;

  /// `true`: only bookmarks validation marked invalid; `false`: only valid.
  final bool? invalid;
  final bool? toRead;
  final bool? favorite;
  final BookmarkSort sort;

  /// Page size, from 1 to [maxLimit].
  final int limit;
  final int offset;

  /// The search words in [text].
  List<String> get words => [
    for (final w in text.split(_whitespace))
      if (w.isNotEmpty) w,
  ];
}
