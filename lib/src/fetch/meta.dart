import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// A page's title and description, as found in its HTML; empty when absent.
typedef PageMeta = ({String title, String description});

/// The title (`<title>`, else `og:title`) and description
/// (`<meta name="description">`, else `og:description`) of an HTML page,
/// with whitespace collapsed. Only the head is parsed when there is one.
PageMeta pageMeta(String text) {
  final end = text.toLowerCase().indexOf('</head>');
  final document = html.parse(end < 0 ? text : text.substring(0, end));
  final metas = document.querySelectorAll('meta');
  return (
    title: _clean(document.querySelector('title')?.text) ?? _meta(metas, 'og:title') ?? '',
    description: _meta(metas, 'description') ?? _meta(metas, 'og:description') ?? '',
  );
}

/// The content of the first `<meta>` whose `name` or `property` is [key]
/// (case-insensitive) and that has some.
String? _meta(List<Element> metas, String key) {
  for (final meta in metas) {
    final name = (meta.attributes['name'] ?? meta.attributes['property'])?.toLowerCase();
    if (name != key) continue;
    final content = _clean(meta.attributes['content']);
    if (content != null) return content;
  }
  return null;
}

final _whitespace = RegExp(r'\s+');

/// [text] trimmed, whitespace runs collapsed; `null` when nothing is left.
String? _clean(String? text) {
  final cleaned = text?.trim().replaceAll(_whitespace, ' ');
  return cleaned == null || cleaned.isEmpty ? null : cleaned;
}
