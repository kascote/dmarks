import 'package:model/model.dart';

/// One request to the server: [path] includes the query string; [body] is
/// sent as JSON. When [cancel] completes, the request is abandoned and its
/// future fails with [Cancelled].
final class ApiRequest {
  const new(this.method, this.path, {this.body, this.cancel});

  final String method;
  final String path;
  final Object? body;
  final Future<void>? cancel;

  @override
  String toString() => '$method $path';
}

/// The server's answer: its status and its JSON body (`null` when empty).
typedef Reply = ({int status, Object? body});

/// Sends a request and decodes the reply. In the browser this is `fetch`;
/// tests pass a fake.
typedef Send = Future<Reply> Function(ApiRequest request);

/// A request that failed: a non-2xx status with the server's [error], or
/// [status] 0 when the server could not be reached.
final class ApiException implements Exception {
  const new(this.status, this.error);

  final int status;
  final ApiError error;

  String get message => error.message;

  @override
  String toString() => 'ApiException($status, $message)';
}

/// A request abandoned through [ApiRequest.cancel].
final class Cancelled implements Exception {
  const new();
}

/// The dmarks JSON API, one method per call the UI makes.
class Api {
  new(this._send);

  final Send _send;

  Future<ServerInfo> info() async => ServerInfo.fromJson(await _call('GET', '/api/info'));

  Future<Stats> stats() async => Stats.fromJson(await _call('GET', '/api/stats'));

  Future<Page<Bookmark>> bookmarks(BookmarkQuery query, {Future<void>? cancel}) async {
    final path = Uri(path: '/api/bookmarks', queryParameters: query.toParams());
    final json = await _call('GET', '$path', cancel: cancel);
    return Page.fromJson(_object(json), Bookmark.fromJson);
  }

  /// The tags on the bookmarks [query] matches, with how many of them have
  /// each, most first.
  Future<List<Tag>> tagsOf(BookmarkQuery query, {Future<void>? cancel}) async {
    final path = Uri(path: '/api/bookmarks/tags', queryParameters: query.toParams());
    return _tagList(await _call('GET', '$path', cancel: cancel));
  }

  Future<Bookmark> bookmark(BookmarkId id) => _bookmark('GET', _path(id));

  /// The bookmark with [url] (in any form `canonicalUrl` accepts), in the
  /// trash too; `null` when there is none.
  Future<Bookmark?> findByUrl(String url) async =>
      (await bookmarks(BookmarkQuery(url: url, state: BookmarkState.all, limit: 1))).items.firstOrNull;

  /// Throws an [ApiException] with status 409, naming the bookmark, when
  /// the URL is already there.
  Future<Bookmark> add(NewBookmark draft) => _bookmark('POST', '/api/bookmarks', draft.toJson());

  Future<Bookmark> update(BookmarkId id, BookmarkPatch patch) => _bookmark('PATCH', _path(id), patch.toJson());

  /// Moves the bookmark to the trash.
  Future<Bookmark> delete(BookmarkId id) => _bookmark('DELETE', _path(id));

  Future<Bookmark> restore(BookmarkId id) => _bookmark('POST', '${_path(id)}/restore');

  Future<Bookmark> addTags(BookmarkId id, List<String> tags) => _bookmark('POST', '${_path(id)}/tags', {'tags': tags});

  Future<Bookmark> removeTag(BookmarkId id, String tag) => _bookmark('DELETE', '${_path(id)}/tags/${_segment(tag)}');

  /// Applies [change] to its bookmarks; completes with their ids.
  Future<List<BookmarkId>> bulk(BulkEdit change) async {
    final reply = _object(await _call('POST', '/api/bookmarks/bulk', body: change.toJson()));
    return [for (final id in reply['ids']! as List<Object?>) BookmarkId(id! as int)];
  }

  Future<List<Tag>> tags() async => _tagList(await _call('GET', '/api/tags'));

  List<Tag> _tagList(Object? json) {
    if (json is! List<Object?>) throw FormatException('Not a tag list', json);
    return [for (final t in json) Tag.fromJson(_object(t))];
  }

  /// Renames [from] to [to]; onto an existing tag, the two merge.
  Future<void> renameTag(String from, String to) => _call('PATCH', '/api/tags/${_segment(from)}', body: {'name': to});

  Future<void> deleteTag(String name) => _call('DELETE', '/api/tags/${_segment(name)}');

  Future<Bookmark> _bookmark(String method, String path, [Object? body]) async =>
      Bookmark.fromJson(_object(await _call(method, path, body: body)));

  Future<Object?> _call(String method, String path, {Object? body, Future<void>? cancel}) async {
    final reply = await _send(ApiRequest(method, path, body: body, cancel: cancel));
    if (reply.status >= 200 && reply.status < 300) return reply.body;
    throw ApiException(reply.status, _error(reply));
  }

  static ApiError _error(Reply reply) {
    try {
      return ApiError.fromJson(reply.body);
    } on FormatException {
      return ApiError('The server answered ${reply.status}');
    }
  }

  static String _path(BookmarkId id) => '/api/bookmarks/${id.value}';

  static String _segment(String text) => Uri.encodeComponent(text);

  static Map<String, Object?> _object(Object? json) =>
      json is Map<String, Object?> ? json : throw FormatException('Not a JSON object', json);
}
