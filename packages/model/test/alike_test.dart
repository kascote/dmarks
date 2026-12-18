import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  List<(List<String>, AlikeReason)> groups(Map<String, int> counts) => [
    for (final g in lookAlikeTags([for (final MapEntry(:key, :value) in counts.entries) Tag(key, value)]))
      ([for (final t in g.tags) t.name], g.reason),
  ];

  test('spelling, plural and other names come together, the most used first', () {
    final found = groups({
      'javascript': 97,
      'js': 23,
      'ecmascript': 4,
      'dart': 186,
      'dartlang': 12,
      'tools': 49,
      'tool': 7,
      'machine-learning': 15,
      'ml': 8,
      'postgres': 11,
      'postgresql': 6,
      'node.js': 3,
      'nodejs': 3,
      'library': 2,
      'libraries': 5,
      'rust': 40,
    });
    expect(
      [for (final (names, _) in found) names],
      [
        ['dart', 'dartlang'],
        ['javascript', 'js', 'ecmascript'],
        ['tools', 'tool'],
        ['machine-learning', 'ml'],
        ['postgres', 'postgresql'],
        ['libraries', 'library'],
        ['node.js', 'nodejs'],
      ],
    );
    expect(
      [for (final (_, why) in found) why.label],
      ['other name', 'other name', 'plural', 'other name', 'other name', 'plural', 'spelling'],
    );
  });

  test('short words, ss endings and erlang stay apart', () {
    final found = lookAlikeTags(const [
      Tag('css', 3),
      Tag('cs', 2),
      Tag('os', 1),
      Tag('o', 1),
      Tag('erlang', 2),
      Tag('er', 1),
    ]);
    expect(found, isEmpty);
    expect(lookAlikeTags(const [Tag('go', 4), Tag('golang', 1)]).single.reason, AlikeReason.otherName);
  });

  test('keep is the most used; key ignores order and counts', () {
    final g = lookAlikeTags(const [Tag('tool', 9), Tag('tools', 2)]).single;
    expect(g.keep, 'tool');
    expect(g.key, lookAlikeTags(const [Tag('tools', 20), Tag('tool', 1)]).single.key);
  });
}
