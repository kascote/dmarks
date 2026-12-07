import 'package:model/model.dart';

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

/// The line above the list: `50 of 1,234`, `3 bookmarks`, `1 bookmark`,
/// `No bookmarks`.
String describeShown(int shown, int total) {
  if (total == 0) return 'No bookmarks';
  if (shown >= total) return '${formatCount(total)} bookmark${total == 1 ? '' : 's'}';
  return '${formatCount(shown)} of ${formatCount(total)}';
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
