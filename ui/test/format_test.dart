import 'package:dmarks_ui/src/format.dart';
import 'package:dmarks_ui/src/route.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  test('formatCount groups thousands', () {
    expect([0, 12, 999, 1000, 1234567, -4200].map(formatCount), ['0', '12', '999', '1,000', '1,234,567', '-4,200']);
  });

  test('describeCount says how many and in what order', () {
    expect(describeCount(const Route(), 0), '');
    expect(describeCount(const Route(), 1), '1 bookmark, newest first');
    expect(describeCount(const Route(tag: 'dev'), 1234), '1,234 bookmarks, newest first');
    expect(describeCount(const Route(text: 'dart'), 1), '1 match, best first');
    expect(describeCount(const Route(text: 'dart'), 3), '3 matches, best first');
    expect(describeCount(const Route(view: View.trash), 2), '2 bookmarks, last deleted first');
  });

  test('describeCut says the list is cut short, and how to narrow it', () {
    expect(describeCut(const Route(), 50, 1284), 'The newest 50 of 1,284. Search or pick a tag to narrow it.');
    expect(describeCut(const Route(tag: 'dev'), 50, 60), 'The newest 50 of 60. Search to narrow it.');
    expect(
      describeCut(const Route(text: 'a'), 50, 312),
      'The best 50 of 312 matches. Add words or pick a tag to narrow it.',
    );
    expect(
      describeCut(const Route(text: 'a', tag: 'dev'), 50, 51),
      'The best 50 of 51 matches. Add words to narrow it.',
    );
    expect(
      describeCut(const Route(view: View.trash), 50, 80),
      'The last 50 deleted of 80. Search or pick a tag to narrow it.',
    );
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
