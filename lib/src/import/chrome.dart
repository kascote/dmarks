import 'entry.dart';

/// Milliseconds from 1601-01-01 (Chrome's epoch) to 1970-01-01.
const _chromeEpochOffsetMs = 11644473600000;

/// The entries of a decoded Chrome `Bookmarks` profile file ([json]).
///
/// Every folder under `roots` (`bookmark_bar`, `other`, `synced`) is a
/// browser root: its name never becomes a tag. Dates are microseconds since
/// 1601, written as strings. Throws [ImportFileError] when there is no
/// `roots` object or a folder's children are not a list.
List<ImportEntry> parseChrome(Object? json) {
  final roots = json is Map<String, Object?> ? json['roots'] : null;
  if (roots is! Map<String, Object?>) {
    throw const ImportFileError('Not a Chrome Bookmarks file: no "roots" object');
  }
  final entries = <ImportEntry>[];
  for (final root in roots.values) {
    if (root is Map<String, Object?> && root['type'] == 'folder') _children(root, const [], entries);
  }
  return entries;
}

void _children(Map<String, Object?> folder, List<String> folders, List<ImportEntry> entries) {
  final children = folder['children'];
  if (children == null) return;
  if (children is! List<Object?>) throw const ImportFileError('Not a Chrome Bookmarks file: children is not a list');
  for (final child in children) {
    if (child is! Map<String, Object?>) {
      throw const ImportFileError('Not a Chrome Bookmarks file: a child is not an object');
    }
    final name = switch (child['name']) {
      final String name => name,
      _ => '',
    };
    switch (child['type']) {
      case 'url':
        entries.add(
          ImportEntry(
            url: switch (child['url']) {
              final String url => url,
              _ => '',
            },
            title: name,
            folders: folders,
            createdAt: _date(child['date_added']),
          ),
        );
      case 'folder':
        _children(child, [...folders, name], entries);
    }
  }
}

DateTime? _date(Object? value) {
  final micros = value is String ? int.tryParse(value) : null;
  return micros == null || micros <= 0 ? null : dateFromMs(micros ~/ 1000 - _chromeEpochOffsetMs);
}
