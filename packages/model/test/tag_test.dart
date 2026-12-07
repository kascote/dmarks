import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeTag', () {
    test('trims, collapses whitespace and lowercases', () {
      expect(normalizeTag('  Dart   Lang\t'), 'dart lang');
      expect(normalizeTag('Ünïcode ÉTÉ'), 'ünïcode été');
      expect(normalizeTag('CI/CD'), 'ci/cd');
    });

    test('rejects empty names and commas', () {
      expect(() => normalizeTag('  '), throwsA(isA<InvalidTag>()));
      expect(() => normalizeTag('a,b'), throwsA(isA<InvalidTag>()));
    });

    test('normalizeTags drops duplicates, keeping order', () {
      expect(normalizeTags(['b', 'A', ' a ', 'B']), ['b', 'a']);
    });
  });
}
