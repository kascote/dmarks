import 'errors.dart';
import 'punycode.dart';

/// Query parameters that only track a click and never select content. Names
/// compare case-insensitively; every `utm_*` parameter is also dropped.
/// Generic names such as `ref` or `source` are not here: real sites use them.
const trackingParams = {
  'fbclid', 'fb_action_ids', 'fb_action_types', 'fb_ref', 'fb_source', // Meta
  'gclid', 'gclsrc', 'dclid', 'gbraid', 'wbraid', '_ga', '_gl', // Google
  'msclkid', // Microsoft
  'yclid', // Yandex
  'twclid', // X
  'ttclid', // TikTok
  'igshid', // Instagram
  'li_fat_id', // LinkedIn
  'mc_cid', 'mc_eid', // Mailchimp
  '_hsenc', '_hsmi', // HubSpot
  'mkt_tok', // Marketo
  'oly_anon_id', 'oly_enc_id', // Omeda
  'vero_id', 'vero_conv', // Vero
  'rb_clickid', '_openstat', 's_cid',
};

const _schemes = {'http', 'https'};

/// The one form a URL is stored and compared in, so the same page bookmarked
/// twice is one bookmark.
///
/// - Scheme and host are lowercased; an internationalized host is stored in
///   its ASCII (punycode) form; the default port is dropped.
/// - An empty path becomes `/`; other trailing slashes stay.
/// - `http` and `https`, and `www.` and no `www.`, stay different URLs.
/// - Tracking parameters ([trackingParams], `utm_*`) are removed; the others
///   keep their order and repeats. An empty query or fragment is dropped;
///   any other fragment stays.
///
/// Throws [InvalidUrl] for text that is not an absolute URL with a host, and
/// [UnsupportedScheme] for a scheme other than `http` or `https`.
String canonicalUrl(String input) {
  final uri = _parse(input);
  try {
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: _asciiHost(uri.host),
      port: uri.hasPort ? uri.port : null,
      path: uri.path.isEmpty ? '/' : uri.path,
      query: _withoutTracking(uri.query),
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    ).toString();
  } on FormatException catch (e) {
    throw InvalidUrl(input, e.message);
  }
}

Uri _parse(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null) throw InvalidUrl(input, 'not a URL');
  if (!uri.hasScheme) throw InvalidUrl(input, 'no scheme (http:// or https://)');
  if (!_schemes.contains(uri.scheme)) throw UnsupportedScheme(input, uri.scheme);
  if (uri.host.isEmpty) throw InvalidUrl(input, 'no host');
  if (uri.port > 65535) throw InvalidUrl(input, 'port out of range');
  return uri;
}

/// Characters a host label may hold besides non-ASCII letters (`_` is not
/// in the standard but real hosts use it).
final _asciiLabelChars = RegExp(r'^[a-z0-9_-]*$');

/// `Uri` lowercases ASCII and percent-encodes the rest of a host; this turns
/// each non-ASCII label into `xn--` punycode instead.
String _asciiHost(String host) {
  if (!host.contains('%')) return host;
  return Uri.decodeComponent(host).toLowerCase().split('.').map(_asciiLabel).join('.');
}

String _asciiLabel(String label) {
  if (!_asciiLabelChars.hasMatch(String.fromCharCodes(label.runes.where((c) => c < 0x80)))) {
    throw FormatException('invalid character in host', label);
  }
  return label.runes.every((c) => c < 0x80) ? label : 'xn--${punycodeEncode(label)}';
}

String? _withoutTracking(String query) {
  final kept = [
    for (final param in query.split('&'))
      if (param.isNotEmpty && !_isTracking(param)) param,
  ];
  return kept.isEmpty ? null : kept.join('&');
}

bool _isTracking(String param) {
  final equals = param.indexOf('=');
  final name = _decodeName(equals < 0 ? param : param.substring(0, equals)).toLowerCase();
  return name.startsWith('utm_') || trackingParams.contains(name);
}

String _decodeName(String raw) {
  try {
    return Uri.decodeQueryComponent(raw);
  } on FormatException {
    return raw;
  }
}

/// [url] as a person reads it: no scheme, `xn--` host labels decoded to
/// Unicode, no lone `/` path; path, query and fragment as stored. Text that
/// does not parse comes back unchanged.
String displayUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return url;
  final at = url.indexOf(uri.host, url.indexOf('//') + 2);
  if (at < 0) return url;
  final rest = url.substring(at + uri.host.length);
  return '${unicodeHost(uri.host)}${rest == '/' ? '' : rest}';
}

/// The site of [url] as a person reads it: the host alone, decoded as in
/// [displayUrl], without a leading `www.`. Text that does not parse comes
/// back unchanged.
String displayHost(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return url;
  final host = unicodeHost(uri.host);
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// [host] with each `xn--` label decoded; a label that is not valid
/// punycode stays as it is.
String unicodeHost(String host) => host.split('.').map(_unicodeLabel).join('.');

String _unicodeLabel(String label) {
  if (!label.toLowerCase().startsWith('xn--')) return label;
  try {
    return punycodeDecode(label.substring(4));
  } on FormatException {
    return label;
  }
}
