import 'errors.dart';

/// A tag and how many active (not deleted) bookmarks carry it.
final class Tag {
  const new(this.name, this.count, {this.lastUsed, this.oftenWith = const []});

  factory fromJson(Map<String, Object?> json) => switch (json) {
    {'name': final String name, 'count': final int count} => Tag(
      name,
      count,
      lastUsed: switch (json['lastUsed']) {
        final String at => DateTime.parse(at).toUtc(),
        _ => null,
      },
      oftenWith: switch (json['oftenWith']) {
        final List<Object?> names => names.whereType<String>().toList(),
        _ => const [],
      },
    ),
    _ => throw FormatException('Not a tag', json),
  };

  final String name;

  /// How many bookmarks, out of the trash, have it.
  final int count;

  /// When the newest of those bookmarks was added; `null` when none.
  final DateTime? lastUsed;

  /// The tags most often on the same bookmarks, most shared first: three
  /// at most.
  final List<String> oftenWith;

  Map<String, Object?> toJson() => {
    'name': name,
    'count': count,
    'lastUsed': lastUsed?.toUtc().toIso8601String(),
    'oftenWith': oftenWith,
  };

  @override
  String toString() => 'Tag($name, $count)';
}

final _whitespace = RegExp(r'\s+');

/// The one form a tag name is stored and compared in: trimmed, inner
/// whitespace collapsed to one space, lowercased (Unicode-aware).
///
/// Throws [InvalidTag] when the result is empty or has a comma (commas
/// separate tags on the command line).
String normalizeTag(String input) {
  final name = input.trim().replaceAll(_whitespace, ' ').toLowerCase();
  if (name.isEmpty) throw InvalidTag(input, 'empty');
  if (name.contains(',')) throw InvalidTag(input, 'commas are not allowed');
  return name;
}

/// [normalizeTag] on each of [inputs], duplicates dropped, first seen first.
List<String> normalizeTags(Iterable<String> inputs) => {for (final t in inputs) normalizeTag(t)}.toList();
