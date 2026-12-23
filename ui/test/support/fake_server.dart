import 'dart:async';

import 'package:dmarks_ui/state.dart';
import 'package:model/model.dart';

/// An in-memory stand-in for the dmarks API, as a [Send]: enough of the
/// server's rules for the UI's tests. It records every request in [log]
/// (as `METHOD path`). With [hold] on, list requests wait until [release].
final class FakeServer {
  new([Iterable<Bookmark> initial = const []]) {
    for (final b in initial) {
      _marks[b.id] = b;
      if (b.id.value >= _nextId) _nextId = b.id.value + 1;
    }
  }

  final Map<BookmarkId, Bookmark> _marks = {};
  int _nextId = 1;
  final List<String> log = [];

  /// When true, `GET /api/bookmarks` waits in [held] until [release].
  bool hold = false;
  final List<Completer<void>> held = [];

  /// Status to fail the next request with, if any.
  int? failNext;

  Bookmark operator [](int id) => _marks[BookmarkId(id)]!;

  /// Lets the oldest held request (or [index]) answer.
  Future<void> release([int index = 0]) async {
    held.removeAt(index).complete();
    await pumpQueue();
  }

  Future<Reply> send(ApiRequest request) async {
    log.add('${request.method} ${request.path}');
    final uri = Uri.parse(request.path);
    final segments = uri.pathSegments.skip(1).toList();
    if (hold && segments.length == 1 && segments.single == 'bookmarks' && request.method == 'GET') {
      final gate = Completer<void>();
      held.add(gate);
      final cancel = request.cancel;
      await Future.any([gate.future, ?cancel]);
      if (!gate.isCompleted) {
        held.remove(gate);
        throw const Cancelled();
      }
    }
    if (failNext case final status?) {
      failNext = null;
      return (status: status, body: const ApiError('Failed on purpose').toJson());
    }
    try {
      return _route(request.method, segments, uri, request.body);
    } on DmarksException catch (e) {
      final status = switch (e) {
        BookmarkExists() => 409,
        BookmarkNotFound() || TagNotFound() => 404,
        _ => 400,
      };
      return (status: status, body: ApiError.of(e).toJson());
    }
  }

  Reply _route(String method, List<String> path, Uri uri, Object? body) => switch ((method, path)) {
    ('GET', ['info']) => (status: 200, body: const ServerInfo(version: '0.1.0', sqlite: '3.51.0').toJson()),
    ('GET', ['stats']) => (status: 200, body: _stats().toJson()),
    ('GET', ['tags']) => (status: 200, body: [for (final t in _tags()) t.toJson()]),
    ('PATCH', ['tags', final name]) => _noContent(() => _renameTag(name, (body! as Map)['name'] as String)),
    ('DELETE', ['tags', final name]) => _noContent(() => _deleteTag(name)),
    ('POST', ['bookmarks']) => (status: 201, body: _add(NewBookmark.fromJson(body)).toJson()),
    ('GET', ['bookmarks']) => (
      status: 200,
      body: _query(BookmarkQuery.fromParams(uri.queryParametersAll)).toJson((b) => b.toJson()),
    ),
    ('GET', ['bookmarks', 'tags']) => (
      status: 200,
      body: [
        for (final t in _tagsOf(BookmarkQuery.fromParams(uri.queryParametersAll))) {'name': t.name, 'count': t.count},
      ],
    ),
    ('POST', ['bookmarks', 'bulk']) => (
      status: 200,
      body: {
        'ids': [for (final id in _bulk(BulkEdit.fromJson(body))) id.value],
      },
    ),
    ('GET', ['bookmarks', final id]) => (status: 200, body: _get(id).toJson()),
    ('PATCH', ['bookmarks', final id]) => (status: 200, body: _patch(_get(id), BookmarkPatch.fromJson(body)).toJson()),
    ('DELETE', ['bookmarks', final id]) => (status: 200, body: _put(_get(id), deletedAt: _now).toJson()),
    ('POST', ['bookmarks', final id, 'restore']) => (status: 200, body: _put(_get(id), deletedAt: null).toJson()),
    ('POST', ['bookmarks', final id, 'tags']) => (
      status: 200,
      body: _put(
        _get(id),
        tags: {..._get(id).tags, ...normalizeTags(((body! as Map)['tags'] as List).cast<String>())},
      ).toJson(),
    ),
    ('DELETE', ['bookmarks', final id, 'tags', final tag]) => (
      status: 200,
      body: _put(_get(id), tags: _get(id).tags.where((t) => t != tag)).toJson(),
    ),
    _ => throw StateError('FakeServer: no route for $method /api/${path.join('/')}'),
  };

  static Reply _noContent(void Function() run) {
    run();
    return (status: 204, body: null);
  }

  static final _now = DateTime.utc(2026, 1, 2);

  Bookmark _get(String id) => _marks[BookmarkId(int.parse(id))] ?? (throw BookmarkNotFound(BookmarkId(int.parse(id))));

  Bookmark _add(NewBookmark draft) {
    final url = canonicalUrl(draft.url);
    final other = _marks.values.where((o) => o.url == url).firstOrNull;
    if (other != null) throw BookmarkExists(other.id, url, deleted: other.isDeleted);
    final id = BookmarkId(_nextId++);
    return _marks[id] = Bookmark(
      id: id,
      url: url,
      title: draft.title.trim(),
      description: draft.description.trim(),
      tags: normalizeTags(draft.tags)..sort(),
      toRead: draft.toRead,
      favorite: draft.favorite,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  Bookmark _patch(Bookmark b, BookmarkPatch p) {
    final url = p.url == null ? b.url : canonicalUrl(p.url!);
    final other = _marks.values.where((o) => o.url == url && o.id != b.id).firstOrNull;
    if (other != null) throw BookmarkExists(other.id, url, deleted: other.isDeleted);
    return _put(b, url: url, title: p.title, description: p.description, toRead: p.toRead, favorite: p.favorite);
  }

  Bookmark _put(
    Bookmark b, {
    String? url,
    String? title,
    String? description,
    bool? toRead,
    bool? favorite,
    Iterable<String>? tags,
    Object? deletedAt = _keep,
  }) => _marks[b.id] = Bookmark(
    id: b.id,
    url: url ?? b.url,
    title: title ?? b.title,
    description: description ?? b.description,
    tags: [...tags ?? b.tags]..sort(),
    toRead: toRead ?? b.toRead,
    favorite: favorite ?? b.favorite,
    createdAt: b.createdAt,
    updatedAt: _now,
    deletedAt: identical(deletedAt, _keep) ? b.deletedAt : deletedAt as DateTime?,
    invalidAt: b.invalidAt,
    checkStatus: b.checkStatus,
    redirectUrl: b.redirectUrl,
  );

  static const _keep = Object();

  /// Checks every id first, so a bad one changes nothing.
  List<BookmarkId> _bulk(BulkEdit edit) {
    final ids = edit.ids ?? [for (final b in _marks.values.where((b) => _matches(b, edit.query!))) b.id];
    final marks = [for (final id in ids) _marks[id] ?? (throw BookmarkNotFound(id))];
    final c = edit.change;
    final add = normalizeTags(c.addTags);
    final remove = normalizeTags(c.removeTags);
    for (final b in marks) {
      _put(
        b,
        tags: {...b.tags, ...add}.where((t) => !remove.contains(t)),
        favorite: c.favorite,
        toRead: c.toRead,
        deletedAt: switch (c.trash) {
          true => b.deletedAt ?? _now,
          false => null,
          null => b.deletedAt,
        },
      );
    }
    return ids;
  }

  Page<Bookmark> _query(BookmarkQuery q) {
    final matches = [
      for (final b in _marks.values)
        if (_matches(b, q)) b,
    ]..sort((a, b) => _compare(a, b, q.sort));
    return Page(matches.skip(q.offset).take(q.limit).toList(), matches.length);
  }

  static int _compare(Bookmark a, Bookmark b, BookmarkSort sort) => switch (sort) {
    BookmarkSort.created || BookmarkSort.relevance => _desc(a.createdAt, b.createdAt, a.id, b.id),
    BookmarkSort.updated => _desc(a.updatedAt, b.updatedAt, a.id, b.id),
    BookmarkSort.title => _byTitle(a, b),
  };

  static int _desc(DateTime a, DateTime b, BookmarkId idA, BookmarkId idB) {
    final byTime = b.compareTo(a);
    return byTime != 0 ? byTime : idB.value.compareTo(idA.value);
  }

  static int _byTitle(Bookmark a, Bookmark b) {
    if (a.title.isEmpty != b.title.isEmpty) return a.title.isEmpty ? 1 : -1;
    final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return byTitle != 0 ? byTitle : a.id.value.compareTo(b.id.value);
  }

  List<Tag> _tagsOf(BookmarkQuery q) {
    final counts = <String, int>{};
    for (final b in _marks.values.where((b) => _matches(b, q))) {
      for (final t in b.tags) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    final names = counts.keys.toList()
      ..sort((a, b) => counts[a] != counts[b] ? counts[b]!.compareTo(counts[a]!) : a.compareTo(b));
    return [for (final n in names) Tag(n, counts[n]!)];
  }

  static bool _matches(Bookmark b, BookmarkQuery q) {
    final stateOk = switch (q.state) {
      BookmarkState.active => !b.isDeleted,
      BookmarkState.deleted => b.isDeleted,
      BookmarkState.all => true,
    };
    final haystack = [b.title, b.url, b.description, ...b.tags].join(' ').toLowerCase();
    final tagsOk =
        q.tags.isEmpty || (q.tagMatch == TagMatch.all ? q.tags.every(b.tags.contains) : q.tags.any(b.tags.contains));
    return stateOk &&
        (q.url == null || b.url == canonicalUrl(q.url!)) &&
        (q.toRead == null || b.toRead == q.toRead) &&
        (q.favorite == null || b.favorite == q.favorite) &&
        (q.invalid == null || b.isInvalid == q.invalid) &&
        tagsOk &&
        q.words.every((w) => haystack.contains(w.toLowerCase()));
  }

  Stats _stats() {
    final active = _marks.values.where((b) => !b.isDeleted);
    return Stats(
      active: active.length,
      toRead: active.where((b) => b.toRead).length,
      favorites: active.where((b) => b.favorite).length,
      invalid: active.where((b) => b.isInvalid).length,
      trash: _marks.length - active.length,
      untagged: active.where((b) => b.tags.isEmpty).length,
    );
  }

  List<Tag> _tags() {
    final active = _marks.values.where((b) => !b.isDeleted).toList();
    final names = {for (final b in active) ...b.tags}.toList()..sort();
    return [for (final name in names) _tag(name, active.where((b) => b.tags.contains(name)).toList())];
  }

  static Tag _tag(String name, List<Bookmark> marks) {
    final shared = <String, int>{};
    for (final b in marks) {
      for (final t in b.tags.where((t) => t != name)) {
        shared[t] = (shared[t] ?? 0) + 1;
      }
    }
    final often = shared.keys.toList()
      ..sort((a, b) => shared[a] != shared[b] ? shared[b]!.compareTo(shared[a]!) : a.compareTo(b));
    return Tag(
      name,
      marks.length,
      lastUsed: marks.map((b) => b.createdAt).reduce((a, b) => a.isAfter(b) ? a : b),
      oftenWith: often.take(3).toList(),
    );
  }

  Object? _renameTag(String from, String to) {
    final name = normalizeTag(to);
    if (!_tags().any((t) => t.name == from)) throw TagNotFound(from);
    for (final b in _marks.values.toList()) {
      if (b.tags.contains(from)) _put(b, tags: {...b.tags.where((t) => t != from), name});
    }
    return null;
  }

  Object? _deleteTag(String name) {
    if (!_tags().any((t) => t.name == name)) throw TagNotFound(name);
    for (final b in _marks.values.toList()) {
      if (b.tags.contains(name)) _put(b, tags: b.tags.where((t) => t != name));
    }
    return null;
  }
}

/// A bookmark for tests; [id] also orders them (higher is newer).
Bookmark mark(
  int id, {
  String? url,
  String title = '',
  String description = '',
  List<String> tags = const [],
  bool toRead = false,
  bool favorite = false,
  bool deleted = false,
  bool invalid = false,
  int? checkStatus,
  String? redirectUrl,
}) => Bookmark(
  id: BookmarkId(id),
  url: url ?? 'https://example.com/$id',
  title: title,
  description: description,
  tags: tags,
  toRead: toRead,
  favorite: favorite,
  createdAt: DateTime.utc(2025).add(Duration(days: id)),
  updatedAt: DateTime.utc(2025).add(Duration(days: id)),
  deletedAt: deleted ? DateTime.utc(2025, 6) : null,
  invalidAt: invalid ? DateTime.utc(2025, 6) : null,
  checkStatus: checkStatus,
  redirectUrl: redirectUrl,
);

/// Lets pending futures and timers of zero delay run.
Future<void> pumpQueue() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
