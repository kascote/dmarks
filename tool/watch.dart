/// Rebuilds the UI into `build/ui/` whenever a Dart, HTML, CSS or SVG file
/// under `ui/` or a UI package changes. Pair it with
/// `dart run bin/dmarks.dart serve --web-dir build/ui` and reload the page.
///
///     dart run tool/watch.dart
library;

import 'dart:async';
import 'dart:io';

const watched = ['ui', 'packages/observe/lib', 'packages/domkit/lib', 'packages/model/lib', 'packages/router/lib'];
const extensions = ['.dart', '.html', '.css', '.svg'];
const debounce = Duration(milliseconds: 200);

Future<void> main() async {
  var building = false;
  var again = false;
  Timer? timer;

  Future<void> build() async {
    if (building) {
      again = true;
      return;
    }
    building = true;
    do {
      again = false;
      final result = await Process.run('tool/build_ui.sh', []);
      final time = DateTime.now().toIso8601String().substring(11, 19);
      stdout.write('[$time] ${result.exitCode == 0 ? result.stdout : 'FAILED\n'}');
      if (result.exitCode != 0) stderr.write('${result.stdout}${result.stderr}');
    } while (again);
    building = false;
  }

  await build();
  for (final dir in watched) {
    Directory(dir).watch(recursive: true).where((e) => extensions.any(e.path.endsWith)).listen((_) {
      timer?.cancel();
      timer = Timer(debounce, () => unawaited(build()));
    });
  }
  stdout.writeln('Watching ${watched.join(', ')} (Ctrl-C to stop)');
}
