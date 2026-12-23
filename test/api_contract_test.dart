import 'dart:convert';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/core/bookmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/store.dart';
import 'package:dmarks/src/server/app.dart';
import 'package:dmarks/src/server/assets.dart';
import 'package:dmarks_ui/state.dart';
import 'package:model/model.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

class _EmptyAssets implements AssetSource {
  @override
  String get description => 'empty';

  @override
  Asset? lookup(String path) => null;
}

const _port = 8080;

/// Drives the web UI's [Api] client directly against the real Shelf server
/// and SQLite store, so wire-format drift between client and server is
/// caught on the VM.
void main() {
  late Database db;
  late Api api;

  setUp(() {
    db = openMemoryDatabase();
    final app = appHandler(assets: _EmptyAssets(), marks: Bookmarks(Store(db)), sqliteVersion: '3.99.0');
    final server = serverHandler(app, port: _port, log: (_) {});
    api = Api((request) async {
      final hasBody = request.method != 'GET' && request.method != 'DELETE';
      final response = await server(
        Request(
          request.method,
          Uri.parse('http://localhost:$_port${request.path}'),
          headers: {
            'host': 'localhost:$_port',
            'accept': 'application/json',
            if (hasBody) 'content-type': 'application/json',
          },
          body: hasBody ? jsonEncode(request.body ?? const <String, Object?>{}) : null,
        ),
      );
      final text = await response.readAsString();
      return (status: response.statusCode, body: text.trim().isEmpty ? null : jsonDecode(text));
    });
  });

  tearDown(() => db.close());

  test('info and stats', () async {
    final info = await api.info();
    expect((info.version, info.sqlite), (version, '3.99.0'));

    final stats = await api.stats();
    expect((stats.active, stats.trash, stats.untagged), (0, 0, 0));
  });

  test('bookmark lifecycle, queries, tags and bulk edits', () async {
    final a = await api.add(
      const NewBookmark(url: 'HTTPS://A.example/?utm_source=x', title: 'Alpha', tags: ['Dev', 'ci/cd']),
    );
    expect(a.url, 'https://a.example/');
    expect(a.tags, ['ci/cd', 'dev']);
    expect((await api.bookmark(a.id)).url, a.url);
    expect((await api.findByUrl('https://a.example/'))?.id, a.id);

    final updated = await api.update(a.id, const BookmarkPatch(title: 'Beta', favorite: true));
    expect((updated.title, updated.favorite), ('Beta', true));

    final tagged = await api.addTags(a.id, ['Web Dev']);
    expect(tagged.tags, ['ci/cd', 'dev', 'web dev']);
    final untagged = await api.removeTag(a.id, 'ci/cd');
    expect(untagged.tags, ['dev', 'web dev']);

    final b = await api.add(const NewBookmark(url: 'https://b.example/', tags: ['dev']));
    final page = await api.bookmarks(const BookmarkQuery(tags: ['dev'], sort: BookmarkSort.title));
    expect(page.total, 2);
    expect([for (final m in page.items) m.id], [a.id, b.id]);

    final tagsOf = await api.tagsOf(const BookmarkQuery(tags: ['dev']));
    expect([for (final t in tagsOf) (t.name, t.count)], [('dev', 2), ('web dev', 1)]);

    final allTags = await api.tags();
    expect(allTags.firstWhere((t) => t.name == 'dev').oftenWith, ['web dev']);
    expect(allTags.firstWhere((t) => t.name == 'dev').lastUsed?.isUtc, isTrue);

    await api.renameTag('web dev', 'web');
    expect((await api.bookmark(a.id)).tags, ['dev', 'web']);

    final bulkIds = await api.bulk(
      const BulkEdit.query(BookmarkQuery(tags: ['dev']), BulkChange(addTags: ['core'], toRead: true)),
    );
    expect(bulkIds, unorderedEquals([a.id, b.id]));
    expect((await api.bookmark(b.id)).tags, ['core', 'dev']);
    expect((await api.bookmark(b.id)).toRead, isTrue);

    await api.deleteTag('core');
    expect((await api.bookmark(b.id)).tags, ['dev']);

    final deleted = await api.delete(a.id);
    expect(deleted.isDeleted, isTrue);
    expect((await api.findByUrl('https://a.example/'))?.isDeleted, isTrue);
    final restored = await api.restore(a.id);
    expect(restored.isDeleted, isFalse);
  });

  test('error contracts: 409 conflict, 404 not found, 400 invalid input', () async {
    final a = await api.add(const NewBookmark(url: 'https://a.example/'));
    await api.delete(a.id);

    await expectLater(
      api.add(const NewBookmark(url: 'https://a.example/')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.error.existing?.id, 'existing id', a.id)
            .having((e) => e.error.existing?.deleted, 'existing deleted', isTrue),
      ),
    );
    await expectLater(
      api.bookmark(const BookmarkId(999)),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
    );
    await expectLater(
      api.add(const NewBookmark(url: 'ftp://a.example/')),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 400)),
    );
  });
}
