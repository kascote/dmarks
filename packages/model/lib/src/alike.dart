import 'tag.dart';

/// Why the tags of a [LookAlike] look like one tag.
enum AlikeReason {
  /// The same letters, but for spaces, dashes, dots and the like
  /// (`node.js`, `nodejs`).
  spelling('spelling'),

  /// One is the other with an `s`, `es` or `ies` (`tool`, `tools`).
  plural('plural'),

  /// A short or old name for the other (`js`, `javascript`; `dartlang`,
  /// `dart`).
  otherName('other name');

  new(this.label);

  final String label;
}

/// Tags that are probably one tag: [tags], the most used first, and why.
final class LookAlike {
  const new(this.tags, this.reason);

  final List<Tag> tags;
  final AlikeReason reason;

  /// The name a merge keeps unless told otherwise: the most used.
  String get keep => tags.first.name;

  /// The same group whatever the order or counts: its names, sorted.
  String get key => ([for (final t in tags) t.name]..sort()).join('\n');
}

/// The tags among [tags] that look like the same tag, in groups, the most
/// used groups first (then by name). A group is the tags whose names come to one word
/// once separators are dropped ([AlikeReason.spelling]), a known short or
/// old name is put back to the long one or a `lang` ending dropped
/// ([AlikeReason.otherName]), and a plural ending is dropped
/// ([AlikeReason.plural]). A group is called a spelling when the
/// separators alone bring it together, else a plural when those and the
/// ending do, else other names.
List<LookAlike> lookAlikeTags(List<Tag> tags) {
  final groups = <String, List<Tag>>{};
  for (final t in tags) {
    (groups[_singular(_named(_squash(t.name)))] ??= []).add(t);
  }
  final found = [
    for (final group in groups.values)
      if (group.length > 1) LookAlike(_byUse(group), _reason(group)),
  ];
  int used(LookAlike g) => g.tags.fold(0, (n, t) => n + t.count);
  return found..sort((a, b) => used(a) == used(b) ? a.keep.compareTo(b.keep) : used(b).compareTo(used(a)));
}

List<Tag> _byUse(List<Tag> group) =>
    [...group]..sort((a, b) => a.count == b.count ? a.name.compareTo(b.name) : b.count.compareTo(a.count));

AlikeReason _reason(List<Tag> group) {
  bool same(String Function(String) key) => group.map((t) => key(t.name)).toSet().length == 1;
  if (same(_squash)) return AlikeReason.spelling;
  if (same((n) => _singular(_squash(n)))) return AlikeReason.plural;
  return AlikeReason.otherName;
}

final _separators = RegExp(r'[\s\-_./+]');

String _squash(String name) => name.replaceAll(_separators, '');

/// [word] without a plural ending; short words and those ending in `ss`
/// (`css`, `class`) are left alone, so `os` and `css` stay apart from
/// `o` and `cs`.
String _singular(String word) {
  if (word.length < 4 || word.endsWith('ss')) return word;
  if (word.endsWith('ies')) return '${word.substring(0, word.length - 3)}y';
  if (word.endsWith('ches') || word.endsWith('shes') || word.endsWith('xes')) {
    return word.substring(0, word.length - 2);
  }
  return word.endsWith('s') ? word.substring(0, word.length - 1) : word;
}

/// Short and old names, squashed, and the long name each stands for.
const _otherNames = {
  'js': 'javascript',
  'ecmascript': 'javascript',
  'ts': 'typescript',
  'py': 'python',
  'rb': 'ruby',
  'ml': 'machinelearning',
  'ai': 'artificialintelligence',
  'k8': 'kubernetes',
  'k8s': 'kubernetes',
  'postgresql': 'postgres',
  'pg': 'postgres',
  'db': 'database',
  'docs': 'documentation',
  'doc': 'documentation',
};

/// [word] as its long name: from [_otherNames], or without a `lang`
/// ending (`golang`, `dartlang`, not `erlang`).
String _named(String word) {
  if (_otherNames[word] case final long?) return long;
  if (word.length >= 6 && word.endsWith('lang') && word != 'erlang') return word.substring(0, word.length - 4);
  return word;
}
