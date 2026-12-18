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
  final hint = switch ((searching, route.tag != null)) {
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
