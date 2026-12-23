import 'dart:convert';
import 'dart:io';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:test/test.dart';

import 'support/fixture_server.dart';

/// Runs the CLI, capturing what it writes.
Future<({int code, String out, String err})> run(List<String> args) async {
  final out = _Capture();
  final err = _Capture();
  final code = await IOOverrides.runZoned(() => runCli(args), stdout: () => out, stderr: () => err);
  return (code: code, out: out.text, err: err.text);
}

final class _Capture implements Stdout {
  final _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);

  @override
  bool get hasTerminal => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('an unknown command is a usage error', () async {
    expect(await runCli(['nope']), 64);
  });

  test('a bad --port is a usage error', () async {
    expect(await runCli(['serve', '--port', 'x', '--db', '/nonexistent/never-opened.db']), 64);
  });

  test('serve says so when the port is taken', () async {
    final dir = Directory.systemTemp.createTempSync('dmarks_cli_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Another process holds the port: within one process Dart reports a
    // different error.
    final script = File('${dir.path}/hold.dart')
      ..writeAsStringSync('''
import 'dart:io';
Future<void> main() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  print(socket.port);
  await stdin.drain<void>();
}
''');
    final holder = await Process.start(Platform.resolvedExecutable, [script.path]);
    addTearDown(holder.kill);
    final port = await holder.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final result = await run(['serve', '--port', port, '--db', '${dir.path}/dmarks.db']);
    expect(result.code, 1);
    expect(result.err, contains('Port $port is already in use'));
  });

  group('import', () {
    late Directory dir;
    late String db;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('dmarks_cli_');
      db = '${dir.path}/dmarks.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    int count() {
      final conn = openDatabase(db);
      try {
        return conn.select('SELECT count(*) AS n FROM bookmarks').single['n'] as int;
      } finally {
        conn.close();
      }
    }

    test('imports a file and, the second time, adds nothing', () async {
      const file = 'test/fixtures/import/firefox.html';
      final first = await run(['import', file, '--db', db, '--tag', 'from-firefox']);
      expect(first.code, 0, reason: first.err);
      expect(first.out, contains('Imported $file (html): 7 entries'));
      expect(first.out, contains('4  added'));
      expect(first.out, contains('2  skipped, not http(s)'));
      expect(first.out, contains('Invalid URL "": no scheme'));
      expect(count(), 4);

      final second = await run(['import', file, '--db', db, '--tag', 'from-firefox']);
      expect(second.code, 0);
      expect(second.out, contains('0  added'));
      expect(second.out, contains('4  unchanged'));
      expect(count(), 4);
    });

    test('a file that is not the format named imports nothing', () async {
      final r = await run(['import', 'test/fixtures/import/firefox.json', '--format', 'pinboard', '--db', db]);
      expect(r.code, 1);
      expect(r.err, contains('Not a Pinboard export'));
      expect(r.err, contains('Nothing was imported'));
      expect(File(db).existsSync(), isFalse);
      expect(count(), 0);
    });

    test('a file of unknown format asks for --format', () async {
      final file = File('${dir.path}/notes.txt')..writeAsStringSync(jsonEncode({'a': 1}));
      final r = await run(['import', file.path, '--db', db]);
      expect((r.code, r.err.contains('--format')), (1, true));
    });

    test('a missing file is an error', () async {
      final r = await run(['import', '${dir.path}/missing.html', '--db', db]);
      expect((r.code, r.err.contains('Cannot read')), (1, true));
    });

    test('no file, two files or an invalid --tag is a usage error', () async {
      expect((await run(['import', '--db', db])).code, 64);
      expect((await run(['import', 'a', 'b', '--db', db])).code, 64);
      expect((await run(['import', 'test/fixtures/import/pinboard.json', '--tag', ' ', '--db', db])).code, 64);
    });
  });

  group('bookmark commands', () {
    late Directory dir;
    late String db;
    late FixtureServer server;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('dmarks_cli_');
      db = '${dir.path}/dmarks.db';
      server = await FixtureServer.start({
        '/page': html('<title>A page</title><meta name="description" content="About it">'),
        '/gone': html('nope', status: 404),
        '/old': redirect('/page'),
      });
    });
    tearDown(() async {
      await server.close();
      dir.deleteSync(recursive: true);
    });

    Future<({int code, String out, String err})> dm(List<String> args) => run([...args, '--db', db]);

    Future<int> added(String url, [List<String> more = const []]) async {
      final r = await dm(['add', url, '--no-fetch', ...more]);
      expect(r.code, 0, reason: r.err);
      return int.parse(RegExp(r'Bookmark (\d+)').firstMatch(r.out)![1]!);
    }

    test('add fetches the title; adding again shows the existing one', () async {
      final r = await dm(['add', server.url('/page'), '-t', 'a, b', '--to-read']);
      expect(r.code, 0, reason: r.err);
      expect(r.out, contains('Added:'));
      expect(r.out, contains('A page'));
      expect(r.out, contains('About it'));
      expect(r.out, contains('to read'));
      expect(r.out, contains(', 200'));
      final again = await dm(['add', server.url('/page')]);
      expect((again.code, again.out.contains('Already bookmarked:')), (0, true));
      expect(server.requests, ['/page'], reason: 'an existing URL is not fetched');
    });

    test('add warns about a dead page and adds it invalid', () async {
      final r = await dm(['add', server.url('/gone')]);
      expect(r.code, 0);
      expect(r.err, contains('the page answered 404'));
      expect(r.out, contains('invalid'));
    });

    test('add says when the URL is in the trash; bad URLs fail', () async {
      final id = await added('https://a.example/');
      await dm(['delete', '$id']);
      final r = await dm(['add', 'https://a.example', '--no-fetch']);
      expect(r.out, contains('dmarks restore $id'));
      final bad = await dm(['add', 'ftp://a.example/', '--no-fetch']);
      expect(bad.code, 1);
      expect(bad.err, contains('Unsupported URL scheme'));
      expect((await dm(['add', '--no-fetch'])).code, 64);
    });

    test('list: words, filters, paging and JSON', () async {
      await added('https://a.example/', ['--title', 'Alpha', '-t', 'x']);
      await added('https://b.example/', ['--title', 'Beta', '-t', 'x,y', '--favorite']);
      await added('https://c.example/', ['--title', 'Gamma']);

      final all = await dm(['list']);
      expect(all.out, contains('1–3 of 3'));
      expect(all.out.indexOf('Gamma'), lessThan(all.out.indexOf('Alpha')), reason: 'newest first');

      expect((await dm(['list', 'alp'])).out, allOf(contains('Alpha'), isNot(contains('Beta'))));
      final ranked = (await dm(['list', 'x'])).out;
      expect(ranked.indexOf('Gamma'), greaterThan(ranked.indexOf('Alpha')), reason: 'tag match before URL-only');
      final byDate = (await dm(['list', 'x', '--sort', 'created'])).out;
      expect(byDate.indexOf('Gamma'), lessThan(byDate.indexOf('Alpha')));
      expect((await dm(['list', '-t', 'x', '-t', 'y', '--all-tags'])).out, contains('1–1 of 1'));
      expect((await dm(['list', '--favorite'])).out, allOf(contains('Beta'), contains('(favorite)')));
      expect((await dm(['list', '--no-favorite'])).out, contains('1–2 of 2'));
      expect((await dm(['list', '--limit', '1'])).out, contains('1–1 of 3 (next: --offset 1)'));
      expect((await dm(['list', 'nothing'])).out, contains('No bookmarks.'));

      final json = jsonDecode((await dm(['list', '--json', '--sort', 'title'])).out) as Map<String, Object?>;
      expect(json['total'], 3);
      expect(
        [for (final b in json['items']! as List<Object?>) (b! as Map<String, Object?>)['title']],
        ['Alpha', 'Beta', 'Gamma'],
      );

      expect((await dm(['list', '--limit', '0'])).code, 64);
      expect((await dm(['list', '--limit', '501'])).code, 64);
    });

    test('show and update', () async {
      final id = await added('https://a.example/');
      final updated = await dm(['update', '$id', '--title', 'New', '--to-read', '--url', 'https://b.example']);
      expect(updated.code, 0, reason: updated.err);
      final shown = jsonDecode((await dm(['show', '$id', '--json'])).out) as Map<String, Object?>;
      expect((shown['title'], shown['toRead'], shown['url']), ('New', true, 'https://b.example/'));
      expect((await dm(['update', '$id', '--no-to-read'])).out, isNot(contains('to read')));

      await added('https://c.example/');
      final clash = await dm(['update', '$id', '--url', 'https://c.example/']);
      expect(clash.code, 1);
      expect(clash.err, contains('already has https://c.example/'));
      expect((await dm(['update', '$id'])).code, 64, reason: 'nothing to change');
      expect((await dm(['show', '999'])).code, 1);
      expect((await dm(['show', 'abc'])).code, 64);
    });

    test('delete, restore and purge several ids; a missing one fails alone', () async {
      final a = await added('https://a.example/');
      final b = await added('https://b.example/');
      final deleted = await dm(['delete', '$a', '999', '$b']);
      expect(deleted.code, 1);
      expect(deleted.err, contains('No bookmark 999.'));
      expect('Deleted'.allMatches(deleted.out), hasLength(2));
      expect((await dm(['list', '--state', 'deleted'])).out, contains('1–2 of 2'));

      expect((await dm(['restore', '$a'])).code, 0);
      final purged = await dm(['purge', '$b']);
      expect(purged.code, 0);
      expect(purged.out, contains('Purged'));
      expect((await dm(['list', '--state', 'all'])).out, contains('1–1 of 1'));
      expect((await dm(['delete'])).code, 64);
    });

    test('tags: add, remove, list with counts, rename (merge) and delete', () async {
      final a = await added('https://a.example/', ['-t', 'dev']);
      final b = await added('https://b.example/', ['-t', 'dev']);
      expect((await dm(['tags', 'add', '$a', 'Web Dev', 'x,y'])).out, contains('[dev, web dev, x, y]'));
      expect((await dm(['tags', 'remove', '$a', 'x'])).out, contains('[dev, web dev, y]'));

      final listed = (await dm(['tags', 'list', '--min', '2'])).out;
      expect(listed, contains('2  dev'));
      expect(listed, contains('1 tag'));
      final json = jsonDecode((await dm(['tags', 'list', '--json'])).out) as List<Object?>;
      expect(json, hasLength(3));

      expect((await dm(['tags', 'rename', 'y', 'zed'])).out, contains('Renamed "y" to "zed".'));
      expect((await dm(['tags', 'rename', 'web dev', 'DEV'])).out, contains('Merged "web dev" into "dev".'));
      final deleted = await dm(['tags', 'delete', 'zed', 'nope']);
      expect(deleted.code, 1);
      expect(deleted.err, contains('No tag "nope".'));
      final shown = jsonDecode((await dm(['show', '$b', '--json'])).out) as Map<String, Object?>;
      expect(shown['tags'], ['dev']);
      expect((await dm(['tags', 'add', '$a'])).code, 64);
      expect((await dm(['tags'])).code, 64);
    });

    test('validate: checks what is due, then nothing until --all', () async {
      final page = await added(server.url('/page'));
      final gone = await added(server.url('/gone'));
      final first = await dm(['validate', '--verbose']);
      expect(first.code, 0, reason: first.err);
      expect(first.out, contains('Checked 2 bookmarks:'));
      expect(first.out, contains('ok       $page'));
      expect(first.out, contains('dead     $gone'));
      expect(first.out, contains('1 now invalid.'));
      final shown = jsonDecode((await dm(['show', '$page', '--json'])).out) as Map<String, Object?>;
      expect(shown['title'], 'A page');

      expect((await dm(['validate'])).out, contains('Nothing to check'));
      expect((await dm(['validate', '--invalid'])).out, contains('Checked 1 bookmark:'));
      expect((await dm(['validate', '$page'])).out, contains('Checked 1 bookmark:'));
      expect((await dm(['validate', '$page', '--all'])).code, 64);
    });

    test('validate suggests a permanent redirect and applies it on request', () async {
      final id = await added(server.url('/old'));
      server.routes['/old'] = redirect('/page', status: 308);
      final suggested = await dm(['validate']);
      expect(suggested.out, contains('1 permanently redirects'));
      final applied = await dm(['validate', '$id', '--apply-redirects', '-v']);
      expect(applied.out, contains('moved to ${server.url('/page')}'));
    });

    test('backup writes a copy and never overwrites one', () async {
      await added('https://a.example/');
      final target = '${dir.path}/copy.db';
      final r = await dm(['backup', target]);
      expect(r.code, 0, reason: r.err);
      expect(r.out, contains('to $target'));
      final copy = openDatabase(target);
      expect(copy.select('SELECT url FROM bookmarks').single['url'], 'https://a.example/');
      copy.close();
      final again = await dm(['backup', target]);
      expect(again.code, 1);
      expect(again.err, contains('exists'));

      final byDefault = await dm(['backup']);
      expect(byDefault.out, contains('${dir.path}/backups/dmarks-'));
    });
  });
}
