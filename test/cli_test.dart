import 'package:dmarks/dmarks.dart';
import 'package:test/test.dart';

void main() {
  test('an unknown command is a usage error', () async {
    expect(await runCli(['nope']), 64);
  });

  test('a bad --port is a usage error', () async {
    expect(await runCli(['serve', '--port', 'x', '--db', '/nonexistent/never-opened.db']), 64);
  });
}
