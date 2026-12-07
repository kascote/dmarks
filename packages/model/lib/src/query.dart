import 'errors.dart';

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

  /// Best match for the search words first: a word in the title counts
  /// most, then in a tag, then in the URL or the description. Ties, and a
  /// query without words, newest first.
  relevance,
}

final _whitespace = RegExp(r'\s+');

/// What to list. Every filter narrows the result; a `null` flag means
/// "either".
final class BookmarkQuery {
  const new({
    this.text = '',
    this.url,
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

  /// The query a URL's query parameters describe (as [toParams] writes
  /// them): `q`, `url`, `tag` (repeated), `tagMatch`, `state`, `invalid`, `toRead`,
  /// `favorite` (`true` or `false`), `sort`, `limit`, `offset`. Absent
  /// parameters take their defaults.
  ///
  /// Throws [InvalidQuery] for an unknown parameter, a repeated one other
  /// than `tag`, or a value it cannot read. Ranges (limit, offset) and tag
  /// names are checked where the query runs.
  factory fromParams(Map<String, List<String>> params) {
    final unknown = params.keys.where((k) => !_paramNames.contains(k)).toList();
    if (unknown.isNotEmpty) throw InvalidQuery('unknown parameter "${unknown.first}"');
    String? one(String name) {
      final values = params[name];
      if (values == null || values.isEmpty) return null;
      if (values.length > 1) throw InvalidQuery('"$name" given more than once');
      return values.single;
    }

    return BookmarkQuery(
      text: one('q') ?? '',
      url: one('url'),
      tags: params['tag'] ?? const [],
      tagMatch: _enum(TagMatch.values, 'tagMatch', one('tagMatch')) ?? TagMatch.any,
      state: _enum(BookmarkState.values, 'state', one('state')) ?? BookmarkState.active,
      invalid: _bool('invalid', one('invalid')),
      toRead: _bool('toRead', one('toRead')),
      favorite: _bool('favorite', one('favorite')),
      sort: _enum(BookmarkSort.values, 'sort', one('sort')) ?? BookmarkSort.created,
      limit: _int('limit', one('limit')) ?? defaultLimit,
      offset: _int('offset', one('offset')) ?? 0,
    );
  }

  static const defaultLimit = 50;
  static const maxLimit = 500;

  static const _paramNames = {
    'q',
    'url',
    'tag',
    'tagMatch',
    'state',
    'invalid',
    'toRead',
    'favorite',
    'sort',
    'limit',
    'offset',
  };

  /// Words, separated by whitespace; each one must appear (case-insensitive)
  /// in the title, URL, description or a tag name.
  final String text;

  /// Only the bookmark with this URL, in any form `canonicalUrl` accepts:
  /// how a page finds out whether it is bookmarked already.
  final String? url;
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

  /// This query as URL query parameters, the ones that differ from the
  /// defaults only; [BookmarkQuery.fromParams] reads them back.
  Map<String, List<String>> toParams() => {
    if (text.trim().isNotEmpty) 'q': [text],
    if (url != null) 'url': [url!],
    if (tags.isNotEmpty) 'tag': tags,
    if (tagMatch != TagMatch.any) 'tagMatch': [tagMatch.name],
    if (state != BookmarkState.active) 'state': [state.name],
    if (invalid != null) 'invalid': ['$invalid'],
    if (toRead != null) 'toRead': ['$toRead'],
    if (favorite != null) 'favorite': ['$favorite'],
    if (sort != BookmarkSort.created) 'sort': [sort.name],
    if (limit != defaultLimit) 'limit': ['$limit'],
    if (offset != 0) 'offset': ['$offset'],
  };

  /// The search words in [text].
  List<String> get words => [
    for (final w in text.split(_whitespace))
      if (w.isNotEmpty) w,
  ];
}

T? _enum<T extends Enum>(List<T> values, String name, String? text) {
  if (text == null) return null;
  for (final v in values) {
    if (v.name == text) return v;
  }
  throw InvalidQuery('"$name" must be one of ${values.map((v) => v.name).join(', ')}, not "$text"');
}

bool? _bool(String name, String? text) => switch (text) {
  null => null,
  'true' => true,
  'false' => false,
  _ => throw InvalidQuery('"$name" must be true or false, not "$text"'),
};

int? _int(String name, String? text) {
  if (text == null) return null;
  return int.tryParse(text) ?? (throw InvalidQuery('"$name" must be a whole number, not "$text"'));
}
