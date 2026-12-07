import 'json_body.dart';

/// A bookmark's id. Ids are never reused, even after a purge.
extension type const BookmarkId(int value);

/// A stored bookmark, as the db, the API and `--json` see it.
final class Bookmark {
  const new({
    required this.id,
    required this.url,
    required this.createdAt,
    required this.updatedAt,
    this.title = '',
    this.description = '',
    this.tags = const [],
    this.toRead = false,
    this.favorite = false,
    this.deletedAt,
    this.checkedAt,
    this.checkStatus,
    this.checkError,
    this.checkFailures = 0,
    this.invalidAt,
    this.redirectUrl,
  });

  factory fromJson(Map<String, Object?> json) => switch (json) {
    {
      'id': final int id,
      'url': final String url,
      'title': final String title,
      'description': final String description,
      'tags': final List<Object?> tags,
      'toRead': final bool toRead,
      'favorite': final bool favorite,
      'createdAt': final String createdAt,
      'updatedAt': final String updatedAt,
      'deletedAt': final String? deletedAt,
      'checkedAt': final String? checkedAt,
      'checkStatus': final int? checkStatus,
      'checkError': final String? checkError,
      'checkFailures': final int checkFailures,
      'invalidAt': final String? invalidAt,
      'redirectUrl': final String? redirectUrl,
    } =>
      Bookmark(
        id: BookmarkId(id),
        url: url,
        title: title,
        description: description,
        tags: [
          for (final t in tags)
            if (t is String) t else throw FormatException('Not a tag name', t),
        ],
        toRead: toRead,
        favorite: favorite,
        createdAt: _date(createdAt),
        updatedAt: _date(updatedAt),
        deletedAt: _optionalDate(deletedAt),
        checkedAt: _optionalDate(checkedAt),
        checkStatus: checkStatus,
        checkError: checkError,
        checkFailures: checkFailures,
        invalidAt: _optionalDate(invalidAt),
        redirectUrl: redirectUrl,
      ),
    _ => throw FormatException('Not a bookmark', json),
  };

  final BookmarkId id;

  /// Always in canonical form (`canonicalUrl`); unique across bookmarks,
  /// deleted ones included.
  final String url;
  final String title;
  final String description;

  /// Normalized names (`normalizeTag`), sorted.
  final List<String> tags;
  final bool toRead;
  final bool favorite;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// When it went to the trash; `null` when it is not there.
  final DateTime? deletedAt;

  /// When validation last fetched it, and what it got: an HTTP status or an
  /// error such as a DNS failure or a timeout.
  final DateTime? checkedAt;
  final int? checkStatus;
  final String? checkError;

  /// Consecutive failed checks.
  final int checkFailures;

  /// When validation decided the link is dead; `null` while it is valid.
  final DateTime? invalidAt;

  /// Where the URL permanently redirects, as suggested by validation.
  final String? redirectUrl;

  bool get isDeleted => deletedAt != null;
  bool get isInvalid => invalidAt != null;

  /// Field names are camelCase; dates are ISO 8601 UTC strings. Absent
  /// values are `null`, never left out.
  Map<String, Object?> toJson() => {
    'id': id.value,
    'url': url,
    'title': title,
    'description': description,
    'tags': tags,
    'toRead': toRead,
    'favorite': favorite,
    'createdAt': _iso(createdAt),
    'updatedAt': _iso(updatedAt),
    'deletedAt': _optionalIso(deletedAt),
    'checkedAt': _optionalIso(checkedAt),
    'checkStatus': checkStatus,
    'checkError': checkError,
    'checkFailures': checkFailures,
    'invalidAt': _optionalIso(invalidAt),
    'redirectUrl': redirectUrl,
  };

  @override
  String toString() => 'Bookmark(${id.value}, $url)';
}

/// A bookmark to add. [url] and [tags] are normalized on the way in.
final class NewBookmark {
  const new({
    required this.url,
    this.title = '',
    this.description = '',
    this.tags = const [],
    this.toRead = false,
    this.favorite = false,
    this.createdAt,
  });

  /// A request body to add a bookmark: `url` is required; `title`,
  /// `description`, `tags`, `toRead` and `favorite` are optional. Throws a
  /// [FormatException] for anything else.
  factory fromJson(Object? json) {
    final body = JsonBody(json, _newFields, what: 'a new bookmark');
    return NewBookmark(
      url: body.string('url') ?? (throw const FormatException('"url" is required')),
      title: body.string('title') ?? '',
      description: body.string('description') ?? '',
      tags: body.strings('tags') ?? const [],
      toRead: body.boolean('toRead') ?? false,
      favorite: body.boolean('favorite') ?? false,
    );
  }

  static const _newFields = {'url', 'title', 'description', 'tags', 'toRead', 'favorite'};

  final String url;
  final String title;
  final String description;
  final List<String> tags;
  final bool toRead;
  final bool favorite;

  /// When it was first bookmarked, if known (an import's date); else now.
  final DateTime? createdAt;

  /// The request body [NewBookmark.fromJson] reads ([createdAt] is not
  /// part of it: the server sets it).
  Map<String, Object?> toJson() => {
    'url': url,
    'title': title,
    'description': description,
    'tags': tags,
    'toRead': toRead,
    'favorite': favorite,
  };
}

/// Changes to a bookmark's own fields; `null` leaves a field as it is.
final class BookmarkPatch {
  const new({this.url, this.title, this.description, this.toRead, this.favorite});

  /// A request body to change a bookmark: any of `url`, `title`,
  /// `description`, `toRead` and `favorite`; an absent field is left as it
  /// is. Throws a [FormatException] for anything else, `null` values
  /// included.
  factory fromJson(Object? json) {
    final body = JsonBody(json, _fields, what: 'a bookmark change');
    return BookmarkPatch(
      url: body.string('url'),
      title: body.string('title'),
      description: body.string('description'),
      toRead: body.boolean('toRead'),
      favorite: body.boolean('favorite'),
    );
  }

  static const _fields = {'url', 'title', 'description', 'toRead', 'favorite'};

  final String? url;
  final String? title;
  final String? description;
  final bool? toRead;
  final bool? favorite;

  /// The fields that change, as [BookmarkPatch.fromJson] reads them.
  Map<String, Object?> toJson() => {
    'url': ?url,
    'title': ?title,
    'description': ?description,
    'toRead': ?toRead,
    'favorite': ?favorite,
  };
}

String _iso(DateTime date) => date.toUtc().toIso8601String();

String? _optionalIso(DateTime? date) => date == null ? null : _iso(date);

DateTime _date(String text) => DateTime.parse(text).toUtc();

DateTime? _optionalDate(String? text) => text == null ? null : _date(text);
