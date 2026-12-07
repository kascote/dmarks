import 'dart:convert';

/// Decodes an HTML page's bytes. The charset is the one [declared] in the
/// `Content-Type` header, else the one a `<meta>` in the first 1024 bytes
/// names, else UTF-8. UTF-8 never fails: malformed bytes become U+FFFD.
///
/// Besides UTF-8, only the Latin-1 family is known (`iso-8859-1`,
/// `windows-1252`, `us-ascii`, all read as windows-1252, as browsers do);
/// any other charset is read as UTF-8.
String decodeHtml(List<int> bytes, {String? declared}) {
  final charset = (declared ?? metaCharset(bytes))?.trim().toLowerCase();
  if (charset != null && _latin1Names.contains(charset)) return _decodeWindows1252(bytes);
  final start = _hasUtf8Bom(bytes) ? 3 : 0;
  return const Utf8Decoder(allowMalformed: true).convert(bytes, start);
}

/// The charset a `<meta charset>` or `<meta http-equiv="Content-Type">` in
/// the first 1024 bytes declares, if any.
String? metaCharset(List<int> bytes) {
  final head = latin1.decode(bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes);
  return _metaCharset.firstMatch(head)?[1];
}

final _metaCharset = RegExp(r'''<meta\b[^>]*?\bcharset\s*=\s*["']?\s*([\w.:-]+)''', caseSensitive: false);

const _latin1Names = {
  'iso-8859-1',
  'iso8859-1',
  'latin1',
  'l1',
  'windows-1252',
  'cp1252',
  'x-cp1252',
  'us-ascii',
  'ascii',
};

bool _hasUtf8Bom(List<int> bytes) => bytes.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf;

/// windows-1252 is Latin-1 except for 0x80–0x9F, which hold printable
/// characters (curly quotes, dashes, the euro sign) instead of controls.
String _decodeWindows1252(List<int> bytes) => String.fromCharCodes(bytes.map(_cp1252));

int _cp1252(int byte) => byte >= 0x80 && byte < 0xa0 ? _cp1252High[byte - 0x80] : byte;

/// 0x80–0x9F in windows-1252; the five undefined bytes map to themselves.
const _cp1252High = [
  0x20ac, 0x81, 0x201a, 0x0192, 0x201e, 0x2026, 0x2020, 0x2021, // 80–87
  0x02c6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8d, 0x017d, 0x8f, // 88–8F
  0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, // 90–97
  0x02dc, 0x2122, 0x0161, 0x203a, 0x0153, 0x9d, 0x017e, 0x0178, // 98–9F
];
