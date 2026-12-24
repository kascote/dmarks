import 'package:meta/meta.dart';

/// Outcome returned by a [NavGuard].
sealed class Guard {
  const new();
}

/// Let the navigation proceed.
final class Allow extends Guard {
  const new();
}

/// Abort the navigation, leaving the current route in place.
final class Cancel extends Guard {
  const new();
}

/// Redirect the navigation to [to].
final class Redirect extends Guard {
  const new(this.to, {this.replace = true});

  final String to;
  final bool replace;
}

/// Information passed to a [NavGuard] before a navigation commits.
final class Navigation<T> {
  const new({required this.to, required this.match, this.from});

  /// The location being left, or `null` on initial startup.
  final RouteLocation? from;

  /// The target location.
  final RouteLocation to;

  /// The matched route for [to], or `null` when no route matches.
  final RouteMatch<T>? match;
}

/// A synchronous guard called before a navigation commits.
typedef NavGuard<T> = Guard Function(Navigation<T> nav);

/// A route definition binding a path [pattern] to [data].
///
/// Patterns start with `/` and may include `:name` parameters and a trailing
/// `*` (or `*name`) wildcard. Use [Route.group] to share a prefix and guard
/// across several routes.
final class Route<T> {
  const new(this.pattern, this.data, {this.before});

  final String pattern;
  final T data;
  final NavGuard<T>? before;

  /// Prefixes every route in [routes] with [prefix] and composes an optional
  /// group-level [before] guard ahead of each route's own guard.
  static List<Route<T>> group<T>(String prefix, Iterable<Route<T>> routes, {NavGuard<T>? before}) {
    final base = normalizePath(prefix);
    return [
      for (final route in routes)
        Route<T>(_joinPattern(base, route.pattern), route.data, before: _composeGuards(before, route.before)),
    ];
  }
}

/// A parsed URL location: normalized [path], [queryAll] parameters and [hash]
/// (without leading `#`).
@immutable
final class RouteLocation {
  new({required String path, Map<String, List<String>> queryAll = const {}, this.hash = ''})
    : path = normalizePath(path),
      queryAll = Map.unmodifiable({for (final e in queryAll.entries) e.key: List<String>.unmodifiable(e.value)});

  /// Parses a relative URL such as `'/users/42?tab=posts&tag=a&tag=b#top'`.
  factory parse(String url) {
    final uri = Uri.parse(url);
    return RouteLocation(path: uri.path.isEmpty ? '/' : uri.path, queryAll: uri.queryParametersAll, hash: uri.fragment);
  }

  /// Normalized pathname starting with `/`, with no trailing `/` except `'/'`.
  final String path;

  /// All query values keyed by parameter name, preserving repeated keys.
  final Map<String, List<String>> queryAll;

  /// Fragment without the leading `#`, or `''` when absent.
  final String hash;

  /// First value for query parameter [name], or `null` if absent.
  String? query(String name) => queryAll[name]?.firstOrNull;

  /// Single-value view of [queryAll] (first value per key).
  Map<String, String> get queryMap => {
    for (final e in queryAll.entries)
      if (e.value.isNotEmpty) e.key: e.value.first,
  };

  /// Reconstructs the relative URL string (`path`, optional `?query`, `#hash`).
  String toUrl() {
    final qs = queryAll.isEmpty ? '' : '?${Uri(queryParameters: queryAll).query}';
    final frag = hash.isEmpty ? '' : '#$hash';
    return '$path$qs$frag';
  }

  @override
  bool operator ==(Object other) =>
      other is RouteLocation && path == other.path && hash == other.hash && _queryEquals(queryAll, other.queryAll);

  @override
  int get hashCode => Object.hash(
    path,
    hash,
    Object.hashAllUnordered([for (final e in queryAll.entries) Object.hash(e.key, Object.hashAll(e.value))]),
  );

  @override
  String toString() => 'RouteLocation(${toUrl()})';
}

/// The result of matching a [RouteLocation] against a [Route].
@immutable
final class RouteMatch<T> {
  new({required this.route, required this.location, required Map<String, String> params})
    : params = Map.unmodifiable(params);

  final Route<T> route;
  final RouteLocation location;

  /// Decoded parameter values keyed by name (`'*'` for an unnamed wildcard).
  final Map<String, String> params;

  /// Shorthand for `route.data`.
  T get data => route.data;

  /// Shorthand for `route.pattern`.
  String get pattern => route.pattern;

  @override
  bool operator ==(Object other) =>
      other is RouteMatch<T> &&
      identical(route, other.route) &&
      location == other.location &&
      _mapEquals(params, other.params);

  @override
  int get hashCode => Object.hash(
    route,
    location,
    Object.hashAllUnordered([for (final e in params.entries) Object.hash(e.key, e.value)]),
  );

  @override
  String toString() => 'RouteMatch(${route.pattern}, params: $params)';
}

/// Pure Dart segment-trie matcher with deterministic specificity precedence.
///
/// Precedence at each segment is `static > :param > *wildcard`, regardless of
/// route registration order. Conflicting routes (such as `/users/:id` and
/// `/users/:name`) throw an [ArgumentError] on construction.
final class RouteMatcher<T> {
  new(Iterable<Route<T>> routes) {
    routes.forEach(_insert);
  }

  final _Node<T> _root = _Node<T>();

  /// Matches [location] against the registered routes, or returns `null`.
  RouteMatch<T>? matchLocation(RouteLocation location) {
    final segments = _splitDecoded(location.path);
    final captured = <String>[];
    final hit = _lookup(_root, segments, 0, captured);
    if (hit == null) return null;
    return RouteMatch<T>(route: hit.entry.route, location: location, params: hit.buildParams());
  }

  /// Parses [url] and matches it against the registered routes.
  RouteMatch<T>? match(String url) => matchLocation(RouteLocation.parse(url));

  void _insert(Route<T> route) {
    final parsed = _parsePattern(route.pattern);
    var node = _root;
    for (final seg in parsed.segments) {
      node = switch (seg) {
        _StaticSeg(:final text) => node.statics.putIfAbsent(text, _Node<T>.new),
        _ParamSeg() => node.param ??= _Node<T>(),
      };
    }
    final entry = _Entry<T>(route, parsed.paramNames, parsed.wildcardName);
    if (parsed.wildcardName != null) {
      if (node.wildcard != null) {
        throw ArgumentError('Conflicting routes: "${node.wildcard!.route.pattern}" and "${route.pattern}"');
      }
      node.wildcard = entry;
    } else {
      if (node.exact != null) {
        throw ArgumentError('Conflicting routes: "${node.exact!.route.pattern}" and "${route.pattern}"');
      }
      node.exact = entry;
    }
  }

  _Hit<T>? _lookup(_Node<T> node, List<String> segments, int depth, List<String> captured) {
    if (depth == segments.length) {
      if (node.exact != null) return _Hit<T>(node.exact!, List.of(captured), null);
      if (node.wildcard != null) return _Hit<T>(node.wildcard!, List.of(captured), '');
      return null;
    }

    final seg = segments[depth];
    final staticChild = node.statics[seg];
    if (staticChild != null) {
      final hit = _lookup(staticChild, segments, depth + 1, captured);
      if (hit != null) return hit;
    }

    final paramChild = node.param;
    if (paramChild != null) {
      captured.add(seg);
      final hit = _lookup(paramChild, segments, depth + 1, captured);
      captured.removeLast();
      if (hit != null) return hit;
    }

    if (node.wildcard != null) {
      return _Hit<T>(node.wildcard!, List.of(captured), segments.sublist(depth).join('/'));
    }
    return null;
  }
}

/// Normalizes a path so it starts with `/` and has no trailing `/` unless it is
/// `'/'` itself.
String normalizePath(String path) {
  if (path.isEmpty) return '/';
  var result = path.startsWith('/') ? path : '/$path';
  while (result.length > 1 && result.endsWith('/')) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

/// Fills `:param` and `*wildcard` placeholders in [pattern] with percent-encoded
/// values from [params].
String buildPath(String pattern, {Map<String, String> params = const {}}) {
  final parsed = _parsePattern(pattern);
  final out = <String>[];
  var paramIndex = 0;
  for (final seg in parsed.segments) {
    switch (seg) {
      case _StaticSeg(:final text):
        out.add(Uri.encodeComponent(text));
      case _ParamSeg():
        final name = parsed.paramNames[paramIndex++];
        final value = params[name];
        if (value == null || value.isEmpty) {
          throw ArgumentError.value(params, 'params', 'Missing parameter "$name" for "$pattern"');
        }
        out.add(Uri.encodeComponent(value));
    }
  }
  final wild = parsed.wildcardName;
  if (wild != null) {
    final rest = params[wild] ?? '';
    if (rest.isNotEmpty) {
      out.addAll(rest.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent));
    }
  }
  return '/${out.join('/')}';
}

/// Builds a relative URL from [pattern], [params], optional [query] (`String`
/// or `Iterable<String>` values) and [hash].
String buildUrl(String pattern, {Map<String, String> params = const {}, Map<String, Object>? query, String hash = ''}) {
  final path = buildPath(pattern, params: params);
  final qs = query == null || query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
  final cleanHash = hash.startsWith('#') ? hash.substring(1) : hash;
  final frag = cleanHash.isEmpty ? '' : '#$cleanHash';
  return '$path$qs$frag';
}

// --- Internal helpers ---

final _paramNamePattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

sealed class _Segment {
  const new();
}

final class _StaticSeg extends _Segment {
  const new(this.text);
  final String text;
}

final class _ParamSeg extends _Segment {
  const new();
}

final class _ParsedPattern {
  const new(this.segments, this.paramNames, this.wildcardName);
  final List<_Segment> segments;
  final List<String> paramNames;
  final String? wildcardName;
}

final class _Entry<T> {
  const new(this.route, this.paramNames, this.wildcardName);
  final Route<T> route;
  final List<String> paramNames;
  final String? wildcardName;
}

final class _Node<T> {
  final Map<String, _Node<T>> statics = <String, _Node<T>>{};
  _Node<T>? param;
  _Entry<T>? exact;
  _Entry<T>? wildcard;
}

final class _Hit<T> {
  const new(this.entry, this.captured, this.wildcardValue);
  final _Entry<T> entry;
  final List<String> captured;
  final String? wildcardValue;

  Map<String, String> buildParams() => {
    for (var i = 0; i < entry.paramNames.length; i++) entry.paramNames[i]: captured[i],
    if (entry.wildcardName != null) entry.wildcardName!: wildcardValue ?? '',
  };
}

_ParsedPattern _parsePattern(String pattern) {
  if (!pattern.startsWith('/')) {
    throw ArgumentError.value(pattern, 'pattern', 'Route pattern must start with "/"');
  }
  if (pattern.contains('?') || pattern.contains('#')) {
    throw ArgumentError.value(pattern, 'pattern', 'Route pattern must not include query or hash');
  }
  final normalized = normalizePath(pattern);
  if (normalized == '/') return const _ParsedPattern([], [], null);

  final raw = normalized.substring(1).split('/');
  final segments = <_Segment>[];
  final paramNames = <String>[];
  final seen = <String>{};
  String? wildcardName;

  for (var i = 0; i < raw.length; i++) {
    final part = raw[i];
    if (part.isEmpty) {
      throw ArgumentError.value(pattern, 'pattern', 'Empty segment in route pattern');
    }
    if (part.startsWith('*')) {
      wildcardName = _parseWildcard(pattern, part, isLast: i == raw.length - 1, seen: seen);
    } else if (part.startsWith(':')) {
      paramNames.add(_parseParam(pattern, part, seen));
      segments.add(const _ParamSeg());
    } else {
      segments.add(_StaticSeg(_safeDecode(part)));
    }
  }
  return _ParsedPattern(segments, paramNames, wildcardName);
}

String _parseWildcard(String pattern, String part, {required bool isLast, required Set<String> seen}) {
  if (!isLast) {
    throw ArgumentError.value(pattern, 'pattern', 'Wildcard must be the last segment');
  }
  final name = part == '*' ? '*' : part.substring(1);
  if (name != '*' && !_paramNamePattern.hasMatch(name)) {
    throw ArgumentError.value(pattern, 'pattern', 'Invalid wildcard name "$part"');
  }
  if (!seen.add(name)) {
    throw ArgumentError.value(pattern, 'pattern', 'Duplicate parameter "$name"');
  }
  return name;
}

String _parseParam(String pattern, String part, Set<String> seen) {
  final name = part.substring(1);
  if (!_paramNamePattern.hasMatch(name)) {
    throw ArgumentError.value(pattern, 'pattern', 'Invalid parameter name "$part"');
  }
  if (!seen.add(name)) {
    throw ArgumentError.value(pattern, 'pattern', 'Duplicate parameter "$name"');
  }
  return name;
}

List<String> _splitDecoded(String path) {
  final normalized = normalizePath(path);
  if (normalized == '/') return const [];
  return [
    for (final part in normalized.substring(1).split('/'))
      if (part.isNotEmpty) _safeDecode(part),
  ];
}

String _safeDecode(String segment) {
  try {
    return Uri.decodeComponent(segment);
    // Uri.decodeComponent throws ArgumentError on malformed % escapes (e.g. typed in the URL bar).
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return segment;
  }
}

String _joinPattern(String base, String pattern) {
  if (!pattern.startsWith('/')) {
    throw ArgumentError.value(pattern, 'pattern', 'Route pattern must start with "/"');
  }
  if (base == '/') return normalizePath(pattern);
  if (pattern == '/') return base;
  return '$base${normalizePath(pattern)}';
}

NavGuard<T>? _composeGuards<T>(NavGuard<T>? outer, NavGuard<T>? inner) {
  if (outer == null) return inner;
  if (inner == null) return outer;
  return (nav) => switch (outer(nav)) {
    Allow() => inner(nav),
    final other => other,
  };
}

bool _mapEquals(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}

bool _queryEquals(Map<String, List<String>> a, Map<String, List<String>> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    final other = b[e.key];
    if (other == null || other.length != e.value.length) return false;
    for (var i = 0; i < other.length; i++) {
      if (other[i] != e.value[i]) return false;
    }
  }
  return true;
}
