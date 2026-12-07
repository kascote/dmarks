import 'package:dmarks_ui/src/api.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  late List<ApiRequest> sent;
  late Reply reply;
  late Api api;
  setUp(() {
    sent = [];
    reply = (status: 200, body: null);
    api = Api((r) async {
      sent.add(r);
      return reply;
    });
  });

  test('lists with the query as URL parameters', () async {
    reply = (status: 200, body: {'items': <Object?>[], 'total': 7});
    final page = await api.bookmarks(const BookmarkQuery(text: 'a b', tags: ['x y'], offset: 50));
    expect(page.total, 7);
    expect(sent.single.toString(), 'GET /api/bookmarks?q=a+b&tag=x+y&offset=50');
  });

  test('findByUrl asks for that URL in any state, one at most', () async {
    reply = (status: 200, body: {'items': <Object?>[], 'total': 0});
    expect(await api.findByUrl('https://a.example/?x=1'), isNull);
    expect(sent.single.toString(), 'GET /api/bookmarks?url=https%3A%2F%2Fa.example%2F%3Fx%3D1&state=all&limit=1');
  });

  test('add posts the new bookmark', () async {
    reply = (status: 201, body: mark(3, url: 'https://a.example/', toRead: true).toJson());
    final b = await api.add(const NewBookmark(url: 'https://a.example', toRead: true));
    expect(b.id.value, 3);
    expect(sent.single.toString(), 'POST /api/bookmarks');
    expect(sent.single.body, containsPair('toRead', true));
  });

  test('encodes tag names in paths', () async {
    await api.renameTag('c/d e', 'f');
    expect(sent.single.path, '/api/tags/c%2Fd%20e');
    expect(sent.single.body, {'name': 'f'});
  });

  test('a non-2xx status becomes an ApiException with the server message', () async {
    reply = (
      status: 409,
      body: {
        'error': 'Bookmark 3 already has https://x/',
        'existing': {'id': 3, 'deleted': true},
      },
    );
    await expectLater(
      api.update(const BookmarkId(1), const BookmarkPatch(url: 'https://x/')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.error.existing?.deleted, 'existing deleted', isTrue),
      ),
    );
  });

  test('an error without an API body still says the status', () async {
    reply = (status: 502, body: null);
    await expectLater(api.stats(), throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('502'))));
  });
}
