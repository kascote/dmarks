import 'package:model/model.dart';

import 'route.dart';

/// [n] with a comma every three digits: `1234` → `1,234`.
String formatCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// The line under the list's heading for [route], [total] bookmarks:
/// `1,284 bookmarks, newest first`; empty when there are none.
String describeCount(Route route, int total) {
  if (total == 0) return '';
  final noun = route.text.trim().isEmpty ? (total == 1 ? 'bookmark' : 'bookmarks') : (total == 1 ? 'match' : 'matches');
  return '${formatCount(total)} $noun, ${_order(route)}';
}

/// The line under a list of [route] cut short at [shown] of [total]:
/// `The newest 50 of 1,284. Search or pick a tag to narrow it.`
String describeCut(Route route, int shown, int total) {
  final (n, of) = (formatCount(shown), formatCount(total));
  final searching = route.text.trim().isNotEmpty;
  final lead = route.view == View.trash
      ? 'The last $n deleted of $of.'
      : searching
      ? 'The best $n of $of matches.'
      : 'The newest $n of $of.';
  final hint = switch ((searching, route.tags.isNotEmpty)) {
    (false, false) => 'Search or pick a tag to narrow it.',
    (false, true) => 'Search to narrow it.',
    (true, false) => 'Add words or pick a tag to narrow it.',
    (true, true) => 'Add words to narrow it.',
  };
  return '$lead $hint';
}

/// The order [Route.query] lists [route] in.
String _order(Route route) => route.view == View.trash
    ? 'last deleted first'
    : route.text.trim().isEmpty
    ? 'newest first'
    : 'best first';

/// The sidebar's tags: the [picked] ones first, in the order picked, with
/// their counts in [source] (0 when it has none), then the rest of
/// [source] that matches [words], most used first.
List<Tag> sidebarTags(List<Tag> source, List<String> picked, String words) {
  final counts = {for (final t in source) t.name: t};
  return [
    for (final name in picked) counts[name] ?? Tag(name, 0),
    ...matchingTags([
      for (final t in source)
        if (!picked.contains(t.name)) t,
    ], words),
  ];
}

/// What merging tags [names] into [keep] does, for the merge dialog.
String describeMerge(List<String> names, String keep) {
  final gone = [
    for (final n in names)
      if (n != keep) n,
  ];
  if (gone.isEmpty) return 'Nothing changes.';
  final tagged = gone.map((n) => '“$n”').toList();
  final which = tagged.length == 1
      ? tagged.single
      : '${tagged.sublist(0, tagged.length - 1).join(', ')} or ${tagged.last}';
  final end = gone.length == 1 ? '${tagged.single} goes away' : 'those tags go away';
  return 'Bookmarks tagged $which get “$keep” instead, and $end.';
}

/// What a change of tags on many bookmarks does, for the tags dialog:
/// `adds` and `removes` pair each tag with how many bookmarks it goes on or
/// comes off. `Adds “db” to 5 and “internals” to 6. Removes “old” from 1.`
String describeRetag(List<(String, int)> adds, List<(String, int)> removes) {
  String list(List<(String, int)> parts, String word) {
    final each = [for (final (tag, n) in parts) '“$tag” $word ${formatCount(n)}'];
    return each.length == 1 ? each.single : '${each.sublist(0, each.length - 1).join(', ')} and ${each.last}';
  }

  final adding = adds.where((a) => a.$2 > 0).toList();
  final removing = removes.where((r) => r.$2 > 0).toList();
  return [
    if (adding.isNotEmpty) 'Adds ${list(adding, 'to')}.',
    if (removing.isNotEmpty) 'Removes ${list(removing, 'from')}.',
  ].join(' ');
}

/// The tags page's line under its heading: `43 tags on 85 bookmarks · 12
/// have none`.
String describeTags(int tags, Stats? stats) {
  final count = '${formatCount(tags)} tag${tags == 1 ? '' : 's'}';
  if (stats == null) return count;
  final on = '$count on ${formatCount(stats.active)} bookmark${stats.active == 1 ? '' : 's'}';
  return stats.untagged == 0 ? on : '$on · ${formatCount(stats.untagged)} have none';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// [date] in local time as `5 Mar 2024`; the year is left out when it is
/// [now]'s.
String formatDate(DateTime date, {DateTime? now}) {
  final local = date.toLocal();
  final year = local.year == (now ?? DateTime.now()).year ? '' : ' ${local.year}';
  return '${local.day} ${_months[local.month - 1]}$year';
}

/// What validation found wrong with [b], for a badge: `null` while the link
/// is fine (or never checked).
String? describeCheck(Bookmark b) {
  if (!b.isInvalid) return null;
  final why = switch ((b.checkStatus, b.checkError)) {
    (final int status, _) => 'HTTP $status',
    (_, final String error) => error,
    _ => null,
  };
  return why == null ? 'Dead link' : 'Dead link · $why';
}

/// The text shown for [b]'s title: its title, else its URL for display.
String displayTitle(Bookmark b) => b.title.trim().isEmpty ? displayUrl(b.url) : b.title;

final _whitespace = RegExp(r'\s+');

/// The tags whose name holds every word of [text], most used first, then
/// by name.
List<Tag> matchingTags(List<Tag> tags, String text) {
  final words = text.toLowerCase().split(_whitespace).where((w) => w.isNotEmpty).toList();
  return [
    for (final t in tags)
      if (words.every(t.name.contains)) t,
  ]..sort((a, b) => a.count != b.count ? b.count.compareTo(a.count) : a.name.compareTo(b.name));
}

/// The tags on [marks], with how many of them have each, most first.
List<Tag> tagsAmong(List<Bookmark> marks) {
  final counts = <String, int>{};
  for (final b in marks) {
    for (final t in b.tags) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
  }
  final names = counts.keys.toList()
    ..sort((a, b) => counts[a] == counts[b] ? a.compareTo(b) : counts[b]!.compareTo(counts[a]!));
  return [for (final n in names) Tag(n, counts[n]!)];
}
