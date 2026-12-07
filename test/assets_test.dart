import 'dart:io';

import 'package:dmarks/src/server/assets.dart';
import 'package:test/test.dart';

void main() {
  group('DirectoryAssets', () {
    late Directory dir;
    late DirectoryAssets assets;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('dmarks_assets_');
      File('${dir.path}/index.html').writeAsStringSync('<p>hi</p>');
      File('${dir.path}/.secret').writeAsStringSync('no');
      Directory('${dir.path}/css').createSync();
      File('${dir.path}/css/site.css').writeAsStringSync('p {}');
      assets = DirectoryAssets(dir.path);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('reads files with their content type', () {
      final asset = assets.lookup('/css/site.css')!;
      expect(asset.contentType, startsWith('text/css'));
      expect(String.fromCharCodes(asset.bytes), 'p {}');
    });

    test('the ETag changes with the content', () {
      final before = assets.lookup('/index.html')!.etag;
      File('${dir.path}/index.html').writeAsStringSync('<p>changed</p>');
      expect(assets.lookup('/index.html')!.etag, isNot(before));
    });

    test('rejects dotfiles, .. and missing files', () {
      expect(assets.lookup('/.secret'), isNull);
      expect(assets.lookup('/css/../index.html'), isNull);
      expect(assets.lookup('/missing.js'), isNull);
    });
  });

  test('the embedded UI has its page and compiled script', () {
    final assets = EmbeddedAssets();
    expect(assets.lookup('/index.html')?.contentType, startsWith('text/html'));
    expect(assets.lookup('/main.dart.js')?.contentType, startsWith('text/javascript'));
    expect(assets.lookup('/main.dart.js.map'), isNull);
  });
}
