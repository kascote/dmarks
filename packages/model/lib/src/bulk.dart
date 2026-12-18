import 'bookmark.dart';
import 'errors.dart';
import 'json_body.dart';
import 'query.dart';

/// What a [BulkEdit] does to each of its bookmarks: tags added and taken
/// off, favorite and to read set, and into the trash (`true`) or out of it
/// (`false`). Every part is optional.
final class BulkChange {
  const new({this.addTags = const [], this.removeTags = const [], this.favorite, this.toRead, this.trash});

  final List<String> addTags;
  final List<String> removeTags;
  final bool? favorite;
  final bool? toRead;
  final bool? trash;

  Map<String, Object?> toJson() => {
    if (addTags.isNotEmpty) 'addTags': addTags,
    if (removeTags.isNotEmpty) 'removeTags': removeTags,
    'favorite': ?favorite,
    'toRead': ?toRead,
    'trash': ?trash,
  };
}

/// One [change] to many bookmarks at once: those with [ids], or every one
/// [query] matches (its limit, offset and sort do not count), in one
/// transaction.
final class BulkEdit {
  const new ids(List<BookmarkId> this.ids, this.change) : query = null;

  const new query(BookmarkQuery this.query, this.change) : ids = null;

  /// A request body: `ids` (a list of bookmark ids) or `query` (an object
  /// of query parameters, as [BookmarkQuery.fromParams] reads them, each a
  /// list of strings), and any of `addTags`, `removeTags`, `favorite`,
  /// `toRead` and `trash`, as [BulkChange] has them. Throws a
  /// [FormatException] for anything else, or for both targets or neither,
  /// and an [InvalidQuery] for a bad query.
  factory fromJson(Object? json) {
    final body = JsonBody(json, _fields, what: 'a bulk change');
    final ids = body.ints('ids');
    final query = body.object('query');
    final change = BulkChange(
      addTags: body.strings('addTags') ?? const [],
      removeTags: body.strings('removeTags') ?? const [],
      favorite: body.boolean('favorite'),
      toRead: body.boolean('toRead'),
      trash: body.boolean('trash'),
    );
    return switch ((ids, query)) {
      (final ids?, null) => BulkEdit.ids([for (final id in ids) BookmarkId(id)], change),
      (null, final query?) => BulkEdit.query(BookmarkQuery.fromParams(_params(query)), change),
      _ => throw const FormatException('Give "ids" or "query", one of them'),
    };
  }

  static const _fields = {'ids', 'query', 'addTags', 'removeTags', 'favorite', 'toRead', 'trash'};

  static Map<String, List<String>> _params(Map<String, Object?> query) => {
    for (final MapEntry(:key, :value) in query.entries)
      key: switch (value) {
        final List<Object?> list when list.every((v) => v is String) => list.cast<String>(),
        _ => throw FormatException('"query.$key" must be a list of strings'),
      },
  };

  final List<BookmarkId>? ids;
  final BookmarkQuery? query;
  final BulkChange change;

  Map<String, Object?> toJson() => {
    if (ids case final ids?) 'ids': [for (final id in ids) id.value],
    if (query case final query?) 'query': query.toParams(),
    ...change.toJson(),
  };
}
