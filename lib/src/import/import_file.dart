import 'dart:convert';

import 'chrome.dart';
import 'entry.dart';
import 'firefox.dart';
import 'html.dart';
import 'pinboard.dart';

export 'entry.dart';

/// Reads the bytes of an export file as text: UTF-8 (every supported
/// browser writes it), malformed bytes replaced, a byte-order mark dropped.
String decodeImportFile(List<int> bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return text.startsWith('﻿') ? text.substring(1) : text;
}

final _netscapeDoctype = RegExp(r'^\s*<!DOCTYPE\s+NETSCAPE-Bookmark-file-1\s*>', caseSensitive: false);

/// Which format [text] is in, from its content (never its file name).
///
/// Throws [ImportFileError] when it is none of them.
ImportFormat detectFormat(String text) {
  if (_netscapeDoctype.hasMatch(text)) return ImportFormat.html;
  return switch (_tryJson(text)) {
    {'roots': _} => ImportFormat.chrome,
    {'guid': _} || {'typeCode': _} => ImportFormat.firefox,
    List<Object?>() => ImportFormat.pinboard,
    _ => throw const ImportFileError(
      'Cannot tell the format of this file; name it with --format (firefox, chrome, html or pinboard)',
    ),
  };
}

/// The entries of [text] read as [format].
///
/// Throws [ImportFileError] when it is not valid in that format.
List<ImportEntry> parseImportFile(String text, ImportFormat format) => switch (format) {
  ImportFormat.html => parseNetscapeHtml(text),
  ImportFormat.firefox => parseFirefox(_json(text, format)),
  ImportFormat.chrome => parseChrome(_json(text, format)),
  ImportFormat.pinboard => parsePinboard(_json(text, format)),
};

Object? _tryJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

Object? _json(String text, ImportFormat format) {
  try {
    return jsonDecode(text);
  } on FormatException catch (e) {
    throw ImportFileError('Not a ${format.name} export: invalid JSON (${e.message})');
  }
}
