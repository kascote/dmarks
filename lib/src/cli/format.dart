import 'dart:convert';

import 'package:model/model.dart';

/// JSON for `--json`: indented, so it reads in a terminal and pipes to `jq`.
String toJsonText(Object? value) => const JsonEncoder.withIndent('  ').convert(value);

/// One line per bookmark: id, title, URL, tags and flags. [idWidth] aligns
/// the ids of a list.
String bookmarkLine(Bookmark b, {int idWidth = 0}) {
  final id = '${b.id.value}'.padLeft(idWidth);
  final title = b.title.isEmpty ? '' : '${_oneLine(b.title)} — ';
  final tags = b.tags.isEmpty ? '' : '  [${b.tags.join(', ')}]';
  final flags = _flags(b);
  return '$id  $title${b.url}$tags${flags.isEmpty ? '' : '  (${flags.join(', ')})'}';
}

/// Every field of a bookmark, one per line.
String bookmarkDetails(Bookmark b) {
  final rows = <(String, String)>[
    ('URL', b.url),
    ('Title', _oneLine(b.title)),
    ('Description', _oneLine(b.description)),
    ('Tags', b.tags.join(', ')),
    ('Flags', _flags(b).join(', ')),
    ('Created', formatTime(b.createdAt)),
    ('Updated', formatTime(b.updatedAt)),
    if (b.deletedAt case final at?) ('Deleted', formatTime(at)),
    ('Checked', _checked(b)),
    if (b.invalidAt case final at?) ('Invalid', 'since ${formatTime(at)}'),
    if (b.redirectUrl case final url?) ('Redirects to', url),
  ];
  return [
    'Bookmark ${b.id.value}',
    for (final (label, value) in rows) '  ${label.padRight(12)}  ${value.isEmpty ? '—' : value}',
  ].join('\n');
}

/// Local time to the minute: `2026-12-07 10:30`.
String formatTime(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// What the last check found: `2026-12-01 10:00, 200`.
String _checked(Bookmark b) {
  final at = b.checkedAt;
  if (at == null) return 'never';
  final result = b.checkError ?? '${b.checkStatus}';
  final failures = b.checkFailures == 0 ? '' : ' (${_count(b.checkFailures, 'failure')} in a row)';
  return '${formatTime(at)}, $result$failures';
}

List<String> _flags(Bookmark b) => [
  if (b.toRead) 'to read',
  if (b.favorite) 'favorite',
  if (b.isInvalid) 'invalid',
  if (b.isDeleted) 'deleted',
];

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

final _whitespace = RegExp(r'\s+');

String _oneLine(String text) => text.replaceAll(_whitespace, ' ');
