import 'package:dmarks_ui/src/format.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  test('formatCount groups thousands', () {
    expect([0, 12, 999, 1000, 1234567, -4200].map(formatCount), ['0', '12', '999', '1,000', '1,234,567', '-4,200']);
  });

  test('describeShown', () {
    expect(describeShown(0, 0), 'No bookmarks');
    expect(describeShown(1, 1), '1 bookmark');
    expect(describeShown(3, 3), '3 bookmarks');
    expect(describeShown(50, 1234), '50 of 1,234');
  });

  test('formatDate leaves out the current year', () {
    final now = DateTime(2026, 6);
    expect(formatDate(DateTime(2026, 3, 5, 12), now: now), '5 Mar');
    expect(formatDate(DateTime(2024, 12, 31, 12), now: now), '31 Dec 2024');
  });

  test('describeCheck says why a link is dead', () {
    expect(describeCheck(mark(1)), isNull);
    expect(describeCheck(mark(1, invalid: true, checkStatus: 404)), 'Dead link · HTTP 404');
    expect(describeCheck(mark(1, invalid: true)), 'Dead link');
  });

  test('displayTitle falls back to the readable URL', () {
    expect(displayTitle(mark(1, title: 'Hi')), 'Hi');
    expect(displayTitle(mark(1, url: 'https://xn--bcher-kva.example/')), 'bücher.example');
  });

  test('matchingTags filters by every word and sorts by use', () {
    const tags = [Tag('dart', 3), Tag('dev tools', 3), Tag('css', 9), Tag('darts', 1)];
    expect(matchingTags(tags, '').map((t) => t.name), ['css', 'dart', 'dev tools', 'darts']);
    expect(matchingTags(tags, 'DART').map((t) => t.name), ['dart', 'darts']);
    expect(matchingTags(tags, 'to dev').map((t) => t.name), ['dev tools']);
  });
}
