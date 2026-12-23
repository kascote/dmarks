import 'dart:async';

import 'package:model/model.dart';
import 'package:shelf/shelf.dart';

import '../core/bookmarks.dart';
import 'json.dart';

/// The JSON API under `/api/`, what the web UI uses: bookmarks (one at a
/// time or in bulk) and tags. Import, validation, purge and backup are not
/// here; they are CLI commands.
///
/// | Method and path                      | Body                  | Answer          |
/// | ------------------------------------ | --------------------- | --------------- |
/// | `GET /api/info`                      |                       | versions        |
/// | `GET /api/stats`                     |                       | [Stats]         |
/// | `GET /api/bookmarks?<query>`         |                       | [Page]          |
/// | `GET /api/bookmarks/tags?<query>`    |                       | `[Tag]` (1)     |
/// | `POST /api/bookmarks`                | [NewBookmark]         | 201, [Bookmark] |
/// | `POST /api/bookmarks/bulk`           | [BulkEdit]            | `{"ids": [...]}`|
/// | `GET /api/bookmarks/<id>`            |                       | [Bookmark]      |
/// | `PATCH /api/bookmarks/<id>`          | [BookmarkPatch]       | [Bookmark]      |
/// | `DELETE /api/bookmarks/<id>`         |                       | [Bookmark]      |
/// | `POST /api/bookmarks/<id>/restore`   |                       | [Bookmark]      |
/// | `POST /api/bookmarks/<id>/tags`      | `{"tags": [...]}`     | [Bookmark]      |
/// | `DELETE /api/bookmarks/<id>/tags/<t>`|                       | [Bookmark]      |
/// | `GET /api/tags`                      |                       | `[Tag]`         |
/// | `PATCH /api/tags/<t>`                | `{"name": "new"}`     | 204             |
/// | `DELETE /api/tags/<t>`               |                       | 204             |
///
/// (1) The tags on the bookmarks the query matches, with how many of them
/// have each, most first; the query's limit, offset and sort do not count.
///
/// The query parameters are those of [BookmarkQuery.fromParams]. `DELETE`
/// moves a bookmark to the trash; renaming a tag onto an existing one
/// merges them. Errors are [ApiError] bodies: 400 bad input, 404 not
/// found, 405 wrong method, 409 the URL belongs to another bookmark.
Handler apiHandler(Bookmarks marks, {required Map<String, Object?> info}) => _Api(marks, info).handle;

typedef _Action = FutureOr<Response> Function(Request request);

final class _Api {
  new(this._marks, this._info);

  final Bookmarks _marks;
  final Map<String, Object?> _info;

  Future<Response> handle(Request request) async {
    final actions = _resource(request.url.pathSegments.skip(1).toList());
    if (actions == null) return errorResponse(404, 'Not found');
    final action = actions[request.method];
    if (action == null) {
      return jsonResponse(
        405,
        const ApiError('Method not allowed').toJson(),
        headers: {'allow': actions.keys.join(', ')},
      );
    }
    try {
      return await action(request);
    } on DmarksException catch (e) {
      return jsonResponse(statusOf(e), ApiError.of(e).toJson());
    } on FormatException catch (e) {
      return errorResponse(400, e.message);
    }
  }

  /// What can be done at [path] (the segments after `api`), by method; `null`
  /// when nothing is there.
  Map<String, _Action>? _resource(List<String> path) => switch (path) {
    ['info'] => {'GET': (_) => jsonResponse(200, _info)},
    ['stats'] => {'GET': (_) => jsonResponse(200, _marks.stats().toJson())},
    ['bookmarks'] => {'GET': _list, 'POST': _add},
    ['bookmarks', 'tags'] => {'GET': _tagsOf},
    ['bookmarks', 'bulk'] => {'POST': _bulk},
    ['bookmarks', final id, ...final rest] when _parseId(id) != null => _bookmark(_parseId(id)!, rest),
    ['tags'] => {
      'GET': (_) => jsonResponse(200, [for (final t in _marks.tags()) t.toJson()]),
    },
    ['tags', final name] => {
      'PATCH': (r) async {
        _marks.renameTag(name, _newTagName(await readJson(r)));
        return Response(204);
      },
      'DELETE': (_) => _noContent(_marks.deleteTag(name)),
    },
    _ => null,
  };

  Map<String, _Action>? _bookmark(BookmarkId id, List<String> rest) => switch (rest) {
    [] => {
      'GET': (_) => _one(_marks.get(id)),
      'PATCH': (r) async => _one(_marks.update(id, BookmarkPatch.fromJson(await readJson(r)))),
      'DELETE': (_) => _one(_marks.delete(id)),
    },
    ['restore'] => {'POST': (_) => _one(_marks.restore(id))},
    ['tags'] => {'POST': (r) async => _one(_marks.addTags(id, _tagList(await readJson(r))))},
    ['tags', final name] => {
      'DELETE': (_) => _one(_marks.removeTags(id, [name])),
    },
    _ => null,
  };

  Response _list(Request request) {
    final page = _marks.query(BookmarkQuery.fromParams(request.url.queryParametersAll));
    return jsonResponse(200, page.toJson((b) => b.toJson()));
  }

  Future<Response> _bulk(Request request) async {
    final ids = _marks.bulk(BulkEdit.fromJson(await readJson(request)));
    return jsonResponse(200, {
      'ids': [for (final id in ids) id.value],
    });
  }

  Response _tagsOf(Request request) {
    final tags = _marks.tagsOf(BookmarkQuery.fromParams(request.url.queryParametersAll));
    return jsonResponse(200, [
      for (final t in tags) {'name': t.name, 'count': t.count},
    ]);
  }

  Future<Response> _add(Request request) async {
    final b = _marks.add(NewBookmark.fromJson(await readJson(request)));
    return jsonResponse(201, b.toJson(), headers: {'location': '/api/bookmarks/${b.id.value}'});
  }
}

/// The HTTP status for a broken rule.
int statusOf(DmarksException error) => switch (error) {
  BookmarkExists() => 409,
  BookmarkNotFound() || TagNotFound() => 404,
  InvalidUrl() || UnsupportedScheme() || InvalidTag() || InvalidQuery() => 400,
};

BookmarkId? _parseId(String text) {
  final id = int.tryParse(text);
  return id == null || id < 1 || '$id' != text ? null : BookmarkId(id);
}

Response _one(Bookmark b) => jsonResponse(200, b.toJson());

Response _noContent(void _) => Response(204);

List<String> _tagList(Object? json) =>
    JsonBody(json, const {'tags'}, what: 'tags to add').strings('tags') ??
    (throw const FormatException('"tags" is required'));

String _newTagName(Object? json) =>
    JsonBody(json, const {'name'}, what: 'a tag rename').string('name') ??
    (throw const FormatException('"name" is required'));
