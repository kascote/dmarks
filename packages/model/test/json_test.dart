import 'dart:convert';

import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  final created = DateTime.utc(2026, 12, 7, 10, 30);
  final full = Bookmark(
    id: const BookmarkId(7),
    url: 'https://example.com/',
    title: 'Example',
    description: 'A page',
    tags: ['dart', 'web'],
    toRead: true,
    favorite: true,
    createdAt: created,
    updatedAt: created.add(const Duration(hours: 1)),
    deletedAt: created.add(const Duration(hours: 2)),
    checkedAt: created.add(const Duration(hours: 3)),
    checkStatus: 404,
    checkError: 'gone',
    checkFailures: 2,
    invalidAt: created.add(const Duration(hours: 4)),
    redirectUrl: 'https://example.org/',
  );

  group('Bookmark JSON', () {
    test('uses camelCase names, ISO 8601 UTC dates and explicit nulls', () {
      final minimal = Bookmark(
        id: const BookmarkId(1),
        url: 'https://a.example/',
        createdAt: created,
        updatedAt: created,
      );
      expect(minimal.toJson(), {
        'id': 1,
        'url': 'https://a.example/',
        'title': '',
        'description': '',
        'tags': <String>[],
        'toRead': false,
        'favorite': false,
        'createdAt': '2026-12-07T10:30:00.000Z',
        'updatedAt': '2026-12-07T10:30:00.000Z',
        'deletedAt': null,
        'checkedAt': null,
        'checkStatus': null,
        'checkError': null,
        'checkFailures': 0,
        'invalidAt': null,
        'redirectUrl': null,
      });
    });

    test('round-trips through a JSON string', () {
      final decoded = jsonDecode(jsonEncode(full.toJson())) as Map<String, Object?>;
      final back = Bookmark.fromJson(decoded);
      expect(back.toJson(), full.toJson());
      expect(back.createdAt.isUtc, isTrue);
      expect(back.isDeleted && back.isInvalid, isTrue);
    });

    test('local times are written as UTC', () {
      final local = Bookmark(id: const BookmarkId(1), url: 'u', createdAt: created.toLocal(), updatedAt: created);
      expect(local.toJson()['createdAt'], '2026-12-07T10:30:00.000Z');
    });

    test('rejects a malformed object', () {
      expect(() => Bookmark.fromJson({'id': 1}), throwsFormatException);
      expect(() => Bookmark.fromJson({...full.toJson(), 'createdAt': 'yesterday'}), throwsFormatException);
      expect(
        () => Bookmark.fromJson({
          ...full.toJson(),
          'tags': [1],
        }),
        throwsFormatException,
      );
    });
  });

  test('Tag JSON round-trips', () {
    final tag = Tag.fromJson(const Tag('dart', 3).toJson());
    expect((tag.name, tag.count, tag.lastUsed), ('dart', 3, null));
    expect(tag.oftenWith, isEmpty);
    final full = Tag.fromJson(Tag('dart', 3, lastUsed: DateTime.utc(2026, 5, 4), oftenWith: ['flutter']).toJson());
    expect(full.lastUsed, DateTime.utc(2026, 5, 4));
    expect(full.oftenWith, ['flutter']);
    expect(() => Tag.fromJson({'name': 'x'}), throwsFormatException);
  });

  test('Page JSON is {items, total}', () {
    final page = Page([full], 12);
    final json = jsonDecode(jsonEncode(page.toJson((b) => b.toJson()))) as Map<String, Object?>;
    expect(json.keys, ['items', 'total']);
    final back = Page.fromJson(json, Bookmark.fromJson);
    expect(back.total, 12);
    expect(back.items.single.toJson(), full.toJson());
    expect(
      () => Page.fromJson({
        'items': [1],
        'total': 1,
      }, Bookmark.fromJson),
      throwsFormatException,
    );
  });

  test('BookmarkQuery.words splits on any whitespace', () {
    expect(const BookmarkQuery(text: '  dart \t web\nui ').words, ['dart', 'web', 'ui']);
    expect(const BookmarkQuery().words, isEmpty);
  });

  test('BulkEdit reads ids or a query, and the change, strictly', () {
    final byIds = BulkEdit.fromJson(
      jsonDecode(
        '{"ids": [1, 2], "addTags": ["a"], "removeTags": ["b"], "favorite": true, "toRead": false, "trash": true}',
      ),
    );
    expect(byIds.ids, [const BookmarkId(1), const BookmarkId(2)]);
    expect(byIds.toJson(), {
      'ids': [1, 2],
      'addTags': ['a'],
      'removeTags': ['b'],
      'favorite': true,
      'toRead': false,
      'trash': true,
    });
    final byQuery = BulkEdit.fromJson(
      const BulkEdit.query(BookmarkQuery(tags: ['x']), BulkChange(toRead: true)).toJson(),
    );
    expect(byQuery.query!.tags, ['x']);
    expect((byQuery.ids, byQuery.change.toRead), (null, true));
    expect(byQuery.change.addTags, isEmpty);
    for (final bad in [
      '{}',
      '{"ids": [1], "query": {}}',
      '{"ids": ["1"]}',
      '{"query": {"tag": "x"}}',
      '{"ids": [1], "colour": "red"}',
    ]) {
      expect(() => BulkEdit.fromJson(jsonDecode(bad)), throwsFormatException, reason: bad);
    }
    expect(() => BulkEdit.fromJson(jsonDecode('{"query": {"nope": ["1"]}}')), throwsA(isA<InvalidQuery>()));
  });
}
