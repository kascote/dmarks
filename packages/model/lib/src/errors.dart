import 'bookmark.dart';

/// A broken rule: what the CLI turns into a message and the API into a
/// status code. Every rule violation is one of these, so callers can switch
/// on them exhaustively.
sealed class DmarksException implements Exception {
  const new();

  /// A sentence for a person, without a trailing period.
  String get message;

  @override
  String toString() => message;
}

/// Adding a URL, or changing a bookmark to one, that another bookmark has.
/// [deleted] says whether that one is in the trash, so the caller can offer
/// to restore it instead.
final class BookmarkExists extends DmarksException {
  const new(this.id, this.url, {required this.deleted});

  final BookmarkId id;
  final String url;
  final bool deleted;

  @override
  String get message => 'Bookmark ${id.value} already has $url${deleted ? ' (deleted)' : ''}';
}

final class BookmarkNotFound extends DmarksException {
  const new(this.id);

  final BookmarkId id;

  @override
  String get message => 'No bookmark ${id.value}';
}

/// Text that is not an absolute URL with a host.
final class InvalidUrl extends DmarksException {
  const new(this.input, this.reason);

  final String input;
  final String reason;

  @override
  String get message => 'Invalid URL "$input": $reason';
}

/// A well-formed URL whose scheme is not `http` or `https`.
final class UnsupportedScheme extends DmarksException {
  const new(this.input, this.scheme);

  final String input;
  final String scheme;

  @override
  String get message => 'Unsupported URL scheme "$scheme" in "$input": only http and https';
}

final class InvalidTag extends DmarksException {
  const new(this.input, this.reason);

  final String input;
  final String reason;

  @override
  String get message => 'Invalid tag "$input": $reason';
}

final class TagNotFound extends DmarksException {
  const new(this.name);

  final String name;

  @override
  String get message => 'No tag "$name"';
}

/// A query parameter out of range (limit, offset).
final class InvalidQuery extends DmarksException {
  const new(this.reason);

  final String reason;

  @override
  String get message => 'Invalid query: $reason';
}
