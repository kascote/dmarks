@TestOn('browser')
library;

import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart' show Dispose;
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'support/fake_server.dart';

void main() {
  late HTMLElement root;
  late FakeServer server;
  late int closed;
  late Dispose dispose;
  late String title;

  Future<void> mount(AddRequest request, [List<Bookmark> marks = const []]) async {
    server = FakeServer(marks);
    dispose = mountAdd(root, AddState(Api(server.send)), request, close: () => closed++);
    await pumpQueue();
  }

  T find<T extends Element>(String selector) => $<T>(selector, within: root);
  String value(String name) => find<HTMLInputElement>('[name="$name"]').value;
  bool checked(String name) => find<HTMLInputElement>('[name="$name"]').checked;
  HTMLInputElement tagInput() => find('.tag-editor input');
  List<String> chips() => [for (final c in $$<HTMLElement>('.chip', within: root)) c.textContent!];
  void submit() => find<HTMLFormElement>('form').requestSubmit();
  void press(String key, {bool meta = false}) => document.activeElement!.dispatchEvent(
    KeyboardEvent('keydown', KeyboardEventInit(key: key, metaKey: meta, bubbles: true, cancelable: true)),
  );

  setUp(() {
    title = document.title;
    root = el('main');
    document.body!.appendChild(root);
    closed = 0;
  });
  tearDown(() {
    dispose();
    root.remove();
    document.title = title;
  });

  test('prefills a new bookmark from the request; Enter in a field saves and closes', () async {
    await mount(const AddRequest(url: 'https://a.example/x', title: 'A page', text: 'Picked words'));
    expect(find<HTMLElement>('h1').textContent, 'Add bookmark');
    expect(document.title, 'Add bookmark — dmarks');
    expect(find<HTMLElement>('.note').hidden, isTrue);
    expect((value('url'), value('title')), ('https://a.example/x', 'A page'));
    expect(find<HTMLTextAreaElement>('[name="description"]').value, 'Picked words');
    expect(checked('toRead'), isFalse);
    expect(document.activeElement, tagInput(), reason: 'tags are what is left to fill');

    tagInput().value = 'dart, web';
    tagInput().dispatchEvent(Event('input'));
    submit();
    await pumpQueue();
    final b = server[1];
    expect((b.url, b.title, b.description), ('https://a.example/x', 'A page', 'Picked words'));
    expect(b.tags, ['dart', 'web']);
    expect(closed, 1);
    expect(find<HTMLElement>('form').hidden, isTrue);
    expect(find<HTMLElement>('.done').hidden, isFalse);
    expect(find<HTMLElement>('h1').textContent, 'Saved');
  });

  test('read later checks to-read and focuses Save', () async {
    await mount(const AddRequest(url: 'https://a.example/', later: true));
    expect(checked('toRead'), isTrue);
    expect(document.activeElement, find('button.primary'));
    submit();
    await pumpQueue();
    expect(server[1].toRead, isTrue);
  });

  test('a saved URL shows that bookmark to edit its tags', () async {
    await mount(const AddRequest(url: 'https://a.example/', title: 'New title'), [
      mark(1, url: 'https://a.example/', title: 'Old title', tags: ['x']),
    ]);
    expect(find<HTMLElement>('h1').textContent, 'Already saved');
    expect(find<HTMLElement>('.note').hidden, isFalse);
    expect(value('title'), 'Old title');
    expect(chips(), ['x']);

    tagInput().value = 'y';
    press('Enter');
    expect(chips(), ['x', 'y']);
    submit();
    await pumpQueue();
    expect(server[1].tags, ['x', 'y']);
    expect(server.log, isNot(contains('POST /api/bookmarks')));
    expect(closed, 1);
  });

  test('one in the trash says so, and Save restores it', () async {
    await mount(const AddRequest(url: 'https://a.example/'), [mark(1, url: 'https://a.example/', deleted: true)]);
    expect(find<HTMLElement>('h1').textContent, 'In the trash');
    expect(find<HTMLElement>('button.primary').textContent, 'Restore and save');
    submit();
    await pumpQueue();
    expect(server[1].isDeleted, isFalse);
  });

  test('Escape closes without saving; Cmd+Enter saves from the description', () async {
    await mount(const AddRequest(url: 'https://a.example/'));
    press('Escape');
    expect(closed, 1);
    expect(server.log, isNot(contains('POST /api/bookmarks')));

    find<HTMLTextAreaElement>('[name="description"]').focus();
    press('Enter', meta: true);
    await pumpQueue();
    expect(server.log, contains('POST /api/bookmarks'));
    expect(closed, 2);
  });

  test('a page that cannot be saved says why, and the URL can be fixed', () async {
    await mount(const AddRequest(url: 'chrome://settings'));
    expect(find<HTMLElement>('.form-error').hidden, isFalse);
    expect(find<HTMLElement>('.form-error').textContent, contains('only http and https'));
    find<HTMLInputElement>('[name="url"]').value = 'https://a.example/';
    submit();
    await pumpQueue();
    expect(server[1].url, 'https://a.example/');
  });

  test('a failed save keeps the form and says why', () async {
    await mount(const AddRequest(url: 'https://a.example/'));
    server.failNext = 500;
    submit();
    await pumpQueue();
    expect(closed, 0);
    expect(find<HTMLElement>('.form-error').textContent, 'Failed on purpose');
    expect(find<HTMLButtonElement>('button.primary').disabled, isFalse);
  });
}
