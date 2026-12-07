import 'package:dmarks_ui/src/api.dart';
import 'package:dmarks_ui/src/edit.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  final original = mark(1, title: 'Old', description: 'D', tags: ['a', 'b']);

  Edit edit({String? url, String title = 'Old', String description = 'D', List<String> tags = const ['a', 'b']}) =>
      Edit.between(original, url: url ?? original.url, title: title, description: description, tags: tags);

  test('nothing changed is empty', () {
    expect(edit().isEmpty, isTrue);
    expect(edit(title: '  Old ').isEmpty, isTrue);
  });

  test('only changed fields go in the patch', () {
    final e = edit(title: 'New', description: '');
    expect(e.patch.toJson(), {'title': 'New', 'description': ''});
    expect(e.added, isEmpty);
    expect(e.removed, isEmpty);
  });

  test('flags go in the patch only when given and changed', () {
    Edit flags({bool? toRead, bool? favorite}) => Edit.between(
      original,
      url: original.url,
      title: 'Old',
      description: 'D',
      tags: original.tags,
      toRead: toRead,
      favorite: favorite,
    );
    expect(flags(toRead: false, favorite: false).isEmpty, isTrue);
    expect(flags(toRead: true).patch.toJson(), {'toRead': true});
    expect(flags(favorite: true).patch.toJson(), {'favorite': true});
  });

  test('tags are normalized and diffed', () {
    final e = edit(tags: ['B', ' New  Tag ', 'new tag']);
    expect(e.added, ['new tag']);
    expect(e.removed, ['a']);
    expect(e.patch.toJson(), isEmpty);
    expect(() => edit(tags: ['a,b']), throwsA(isA<InvalidTag>()));
  });

  test('save sends the patch first, then the tags', () async {
    final server = FakeServer([original]);
    final saved = await edit(title: 'New', tags: ['b', 'c']).save(Api(server.send), original.id);
    expect(server.log, ['PATCH /api/bookmarks/1', 'POST /api/bookmarks/1/tags', 'DELETE /api/bookmarks/1/tags/a']);
    expect(saved!.title, 'New');
    expect(saved.tags, ['b', 'c']);
  });

  test('a URL conflict stops the save before the tags', () async {
    final server = FakeServer([original, mark(2)]);
    final e = edit(url: 'https://example.com/2', tags: ['z']);
    await expectLater(
      e.save(Api(server.send), original.id),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    expect(server.log, ['PATCH /api/bookmarks/1']);
  });
}
