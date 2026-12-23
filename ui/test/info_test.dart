import 'package:dmarks_ui/state.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  test('describes the server info', () {
    expect(describeInfo(const ServerInfo(version: '0.1.0', sqlite: '3.51.0')), 'v0.1.0 · SQLite 3.51.0');
  });

  test('ServerInfo rejects another shape', () {
    expect(() => ServerInfo.fromJson({'version': 1}), throwsFormatException);
    expect(() => ServerInfo.fromJson(null), throwsFormatException);
  });
}
