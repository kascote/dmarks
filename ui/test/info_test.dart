import 'package:dmarks_ui/src/info.dart';
import 'package:test/test.dart';

void main() {
  test('describes the server info', () {
    expect(describeInfo({'version': '0.1.0', 'sqlite': '3.51.0'}), 'v0.1.0 · SQLite 3.51.0');
  });

  test('rejects another shape', () {
    expect(() => describeInfo({'version': 1}), throwsFormatException);
    expect(() => describeInfo(null), throwsFormatException);
  });
}
