import 'bookmark.dart';
import 'errors.dart';

/// The body of every API error response: `{"error": "<message>"}`. A
/// conflict over a URL ([BookmarkExists]) adds `"existing": {"id": n,
/// "deleted": bool}`, so the caller can open or restore that bookmark.
final class ApiError {
  const new(this.message, {this.existing});

  factory of(DmarksException error) => ApiError(
    error.message,
    existing: switch (error) {
      BookmarkExists(:final id, :final deleted) => (id: id, deleted: deleted),
      _ => null,
    },
  );

  factory fromJson(Object? json) => switch (json) {
    {'error': final String message, 'existing': {'id': final int id, 'deleted': final bool deleted}} => ApiError(
      message,
      existing: (id: BookmarkId(id), deleted: deleted),
    ),
    {'error': final String message} => ApiError(message),
    _ => throw FormatException('Not an API error', json),
  };

  /// A sentence for a person, without a trailing period.
  final String message;

  /// The bookmark that already has the URL, on a conflict.
  final ({BookmarkId id, bool deleted})? existing;

  Map<String, Object?> toJson() => {
    'error': message,
    if (existing case (:final id, :final deleted)) 'existing': {'id': id.value, 'deleted': deleted},
  };

  @override
  String toString() => message;
}

/// The server's versions, from `GET /api/info`.
final class ServerInfo {
  const new({required this.version, required this.sqlite});

  factory fromJson(Object? json) => switch (json) {
    {'version': final String version, 'sqlite': final String sqlite} => ServerInfo(version: version, sqlite: sqlite),
    _ => throw FormatException('Not server info', json),
  };

  final String version;
  final String sqlite;

  Map<String, Object?> toJson() => {'version': version, 'sqlite': sqlite};

  @override
  String toString() => 'v$version · SQLite $sqlite';
}

/// How many bookmarks each view of the UI has. All but [trash] count
/// active bookmarks only.
final class Stats {
  const new({
    required this.active,
    required this.toRead,
    required this.favorites,
    required this.invalid,
    required this.trash,
    required this.untagged,
  });

  factory fromJson(Object? json) => switch (json) {
    {
      'active': final int active,
      'toRead': final int toRead,
      'favorites': final int favorites,
      'invalid': final int invalid,
      'trash': final int trash,
      'untagged': final int untagged,
    } =>
      Stats(active: active, toRead: toRead, favorites: favorites, invalid: invalid, trash: trash, untagged: untagged),
    _ => throw FormatException('Not stats', json),
  };

  final int active;
  final int toRead;
  final int favorites;
  final int invalid;
  final int trash;

  /// Bookmarks, out of the trash, with no tag.
  final int untagged;

  Map<String, Object?> toJson() => {
    'active': active,
    'toRead': toRead,
    'favorites': favorites,
    'invalid': invalid,
    'trash': trash,
    'untagged': untagged,
  };

  @override
  String toString() => 'Stats(${toJson()})';
}
