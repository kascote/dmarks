import 'dart:convert';
import 'dart:io';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:test/test.dart';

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('an unknown command is a usage error', () async {
    expect(await runCli(['nope']), 64);
  });

  test('a bad --port is a usage error', () async {
    expect(await runCli(['serve', '--port', 'x', '--db', '/nonexistent/never-opened.db']), 64);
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
}
