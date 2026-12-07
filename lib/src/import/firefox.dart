import 'entry.dart';

/// The GUIDs of Firefox's built-in folders (root, menu, toolbar, other,
/// mobile): their names are localized and say nothing about a bookmark, so
/// they never become tags.
const firefoxRootGuids = {'root________', 'menu________', 'toolbar_____', 'unfiled_____', 'mobile______'};

/// The folder that holds Firefox's tags as subfolders. Its content repeats
/// bookmarks that also carry a `tags` field, so it is not walked.
const _tagsRootGuid = 'tags________';

/// The entries of a decoded Firefox JSON backup ([json]).
///
/// Bookmarks bring their `tags` (comma-separated) and `dateAdded`
/// (microseconds since 1970). Separators, keywords and icons are ignored.
/// Throws [ImportFileError] when the root is not a folder or a folder's
/// children are not a list.
List<ImportEntry> parseFirefox(Object? json) {
  if (json is! Map<String, Object?> || _kind(json) != _Kind.folder) {
    throw const ImportFileError('Not a Firefox bookmarks backup: the root is not a folder');
  }
  final entries = <ImportEntry>[];
  _folder(json, const [], entries);
  return entries;
}

enum _Kind { bookmark, folder, other }

/// Current backups say `typeCode` (1 bookmark, 2 folder, 3 separator); older
/// ones only `type`.
_Kind _kind(Map<String, Object?> node) => switch ((node['typeCode'], node['type'])) {
  (1, _) || (null, 'text/x-moz-place') => _Kind.bookmark,
  (2, _) || (null, 'text/x-moz-place-container') => _Kind.folder,
  _ => _Kind.other,
};

void _folder(Map<String, Object?> node, List<String> folders, List<ImportEntry> entries) {
  final guid = node['guid'];
  if (guid == _tagsRootGuid) return;
  final title = node['title'];
  final inside = firefoxRootGuids.contains(guid) || title is! String ? folders : [...folders, title];
  for (final child in _children(node)) {
    switch (_kind(child)) {
      case _Kind.bookmark:
        entries.add(_bookmark(child, inside));
      case _Kind.folder:
        _folder(child, inside, entries);
      case _Kind.other:
        break;
    }
  }
}

/// A folder's children; none when it has no `children`.
List<Map<String, Object?>> _children(Map<String, Object?> folder) => switch (folder['children']) {
  null => const [],
  final List<Object?> children => [
    for (final child in children)
      if (child is Map<String, Object?>)
        child
      else
        throw const ImportFileError('Not a Firefox bookmarks backup: a child is not an object'),
  ],
  _ => throw const ImportFileError('Not a Firefox bookmarks backup: children is not a list'),
};

ImportEntry _bookmark(Map<String, Object?> node, List<String> folders) => ImportEntry(
  url: switch (node['uri']) {
    final String uri => uri,
    _ => '',
  },
  title: switch (node['title']) {
    final String title => title,
    _ => '',
  },
  folders: folders,
  tags: splitTags(node['tags'], ','),
  createdAt: switch (node['dateAdded']) {
    final int micros => dateFromMs(micros ~/ 1000),
    _ => null,
  },
);
