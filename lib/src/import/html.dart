import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'entry.dart';

/// The entries of a Netscape bookmark file, the HTML that Firefox and
/// Chrome export.
///
/// The top-level list and folders marked `PERSONAL_TOOLBAR_FOLDER` or
/// `UNFILED_BOOKMARKS_FOLDER` are browser roots: their names never become
/// tags. A bookmark brings `TAGS` (comma-separated), `ADD_DATE` (seconds
/// since 1970) and the `<DD>` after it as its description. Throws
/// [ImportFileError] when there is no `<DL>` list at all.
List<ImportEntry> parseNetscapeHtml(String text) {
  final top = html.parse(text).querySelector('dl');
  if (top == null) throw const ImportFileError('Not a bookmarks HTML file: no <DL> list');
  final entries = <ImportEntry>[];
  _list(top, const [], entries);
  return entries;
}

const _rootMarks = ['personal_toolbar_folder', 'unfiled_bookmarks_folder'];

/// Walks a `<DL>`. The HTML parser closes a `<DT>` when a `<DD>` starts, so
/// a bookmark's description, or a folder's own list, may sit in the `<DD>`
/// that follows its `<DT>`, or (with an explicit `</DT>`) right after it,
/// instead of inside it.
void _list(Element list, List<String> folders, List<ImportEntry> entries) {
  final items = list.children;
  for (var i = 0; i < items.length; i++) {
    if (items[i].localName != 'dt') continue;
    final after = items.skip(i + 1).takeWhile((e) => e.localName != 'dt').toList();
    _item(items[i], after, folders, entries);
  }
}

/// One `<DT>`, a bookmark (`<A>`) or a folder (`<H3>`), with the elements
/// up to the next `<DT>` ([after]).
void _item(Element item, List<Element> after, List<String> folders, List<ImportEntry> entries) {
  for (final child in item.children) {
    switch (child.localName) {
      case 'a':
        entries.add(_bookmark(child, after.where((e) => e.localName == 'dd').firstOrNull, folders));
      case 'h3':
        final inner = _innerList(item) ?? after.map(_listIn).nonNulls.firstOrNull;
        if (inner == null) continue;
        final root = _rootMarks.any(child.attributes.containsKey);
        _list(inner, root ? folders : [...folders, child.text], entries);
    }
  }
}

Element? _innerList(Element parent) => parent.children.where((e) => e.localName == 'dl').firstOrNull;

Element? _listIn(Element element) => switch (element.localName) {
  'dl' => element,
  'dd' => _innerList(element),
  _ => null,
};

ImportEntry _bookmark(Element link, Element? dd, List<String> folders) => ImportEntry(
  url: link.attributes['href'] ?? '',
  title: link.text,
  description: dd == null ? '' : _ownText(dd),
  folders: folders,
  tags: splitTags(link.attributes['tags'], ','),
  createdAt: dateFromMs(_seconds(link.attributes['add_date'])),
);

int? _seconds(String? value) {
  final seconds = value == null ? null : int.tryParse(value.trim());
  return seconds == null ? null : seconds * 1000;
}

/// The text directly in [element], without that of nested lists.
String _ownText(Element element) => element.nodes.whereType<Text>().map((t) => t.text).join().trim();
