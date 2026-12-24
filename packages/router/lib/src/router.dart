import 'dart:js_interop';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'matcher.dart';

const _maxRedirects = 8;

/// Signal-driven client-side router over `window.history`, `observe` and
/// `domkit`.
///
/// ```dart
/// final router = Router<Page>([
///   Route('/', Page.home),
///   Route('/users/:id', Page.user),
///   Route('/users/profile', Page.profile),
/// ]);
///
/// final scope = Disposer()
///   ..add(router.start())
///   ..add(router.bindLinks(document.body!))
///   ..add(effect(() => render(router.match.value)));
/// ```
final class Router<T> {
  /// Builds a router from [routes].
  ///
  /// When the app is mounted under a subpath, pass [base] (for example
  /// `'/app'`); it is stripped before matching and prepended on navigation.
  new(Iterable<Route<T>> routes, {String base = ''}) : _matcher = RouteMatcher<T>(routes), _base = _parseBase(base);

  final RouteMatcher<T> _matcher;
  final String _base;
  final List<NavGuard<T>> _guards = <NavGuard<T>>[];

  final Signal<RouteLocation> _location = Signal<RouteLocation>(RouteLocation(path: '/'));
  final Signal<RouteMatch<T>?> _match = Signal<RouteMatch<T>?>(null);

  bool _started = false;

  /// The underlying pure-Dart matcher.
  RouteMatcher<T> get matcher => _matcher;

  /// The active [RouteLocation] (path, query, hash).
  ReadonlySignal<RouteLocation> get location => _location;

  /// The active [RouteMatch], or `null` when no route matches [location].
  ReadonlySignal<RouteMatch<T>?> get match => _match;

  /// Registers a global navigation guard that runs before every navigation
  /// (ahead of any matched route's own `before` guard).
  ///
  /// Returns a [Dispose] that removes the guard.
  Dispose before(NavGuard<T> guard) {
    _guards.add(guard);
    var active = true;
    return () {
      if (!active) return;
      active = false;
      _guards.remove(guard);
    };
  }

  /// Syncs the router to `window.location`, runs guards for the initial URL,
  /// and starts listening to `popstate`.
  ///
  /// Returns a [Dispose] that stops listening.
  Dispose start() {
    if (_started) throw StateError('Router is already started');
    _started = true;
    final initial = _readBrowserLocation() ?? RouteLocation(path: '/');
    _commit(initial, replace: true, updateHistory: false, from: null);
    final stopPop = on(window, 'popstate', (_) => _onPopState());
    var active = true;
    return () {
      if (!active) return;
      active = false;
      _started = false;
      stopPop();
    };
  }

  /// Navigates to [url], optionally replacing query parameters with [query] or
  /// the fragment with [hash].
  ///
  /// Uses `pushState` by default, or `replaceState` when [replace] is true.
  /// Returns `false` if a guard cancels the navigation.
  bool navigate(String url, {Map<String, Object>? query, String? hash, bool replace = false}) {
    final target = _resolveTarget(url, query: query, hash: hash);
    return _commit(target, replace: replace, updateHistory: true, from: _started ? _location.peek() : null);
  }

  /// Moves one entry back in browser history.
  void back() => window.history.back();

  /// Moves one entry forward in browser history.
  void forward() => window.history.forward();

  /// Formats a browser `href` for [pattern], prepending `base` when configured.
  String href(String pattern, {Map<String, String> params = const {}, Map<String, Object>? query, String hash = ''}) {
    final relative = buildUrl(pattern, params: params, query: query, hash: hash);
    return _prependBase(relative);
  }

  /// Intercepts clicks inside [root] on elements matching [selector] (default:
  /// `[data-route]`) via one delegated listener.
  ///
  /// Reads the target URL from a non-empty `data-route` attribute first, then
  /// `href`. Adding `data-replace` uses `replaceState`. Modified clicks
  /// (`Cmd`/`Ctrl`/`Shift`/`Alt`/non-primary button), `target` other than
  /// `_self`, `download`, cross-origin links, and paths outside `base` are left
  /// to the browser.
  ///
  /// Returns a [Dispose] that removes the listener.
  Dispose bindLinks(Element root, {String selector = '[data-route]'}) =>
      delegate(root, 'click', selector, _onLinkClick);

  void _onLinkClick(Event event, Element target) {
    if (event.defaultPrevented || !event.isA<MouseEvent>()) return;
    final click = event as MouseEvent;
    if (_isModifiedClick(click) || _leavesApp(target)) return;

    final dataRoute = target.getAttribute('data-route')?.trim();
    final RouteLocation loc;
    if (dataRoute != null && dataRoute.isNotEmpty) {
      loc = RouteLocation.parse(dataRoute);
    } else {
      final resolved = _resolveHref(target.getAttribute('href'));
      if (resolved == null) return;
      loc = resolved;
    }

    event.preventDefault();
    final replace = target.hasAttribute('data-replace');
    _commit(loc, replace: replace, updateHistory: true, from: _started ? _location.peek() : null);
  }

  RouteLocation? _resolveHref(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final current = Uri.parse(window.location.href);
    final resolved = current.resolve(trimmed);
    if (!_sameOrigin(current, resolved)) return null;
    final localPath = _stripBase(resolved.path);
    if (localPath == null) return null;
    return RouteLocation(path: localPath, queryAll: resolved.queryParametersAll, hash: resolved.fragment);
  }

  void _onPopState() {
    final target = _readBrowserLocation();
    if (target == null) return;
    final previous = _location.peek();
    final committed = _commit(target, replace: true, updateHistory: false, from: previous);
    if (!committed) {
      window.history.pushState(null, '', _toBrowserUrl(previous));
    }
  }

  bool _commit(
    RouteLocation target, {
    required bool replace,
    required bool updateHistory,
    required RouteLocation? from,
  }) {
    var current = target;
    var useReplace = replace;
    var syncHistory = updateHistory;

    for (var redirects = 0; ; redirects++) {
      final matched = _matcher.matchLocation(current);
      final outcome = _runGuards(Navigation<T>(from: from, to: current, match: matched));
      switch (outcome) {
        case Allow():
          if (syncHistory) _writeBrowserUrl(current, replace: useReplace);
          batch(() {
            _location.value = current;
            _match.value = matched;
          });
          return true;
        case Cancel():
          return false;
        case Redirect(:final to, replace: final redirectReplace):
          if (redirects >= _maxRedirects) {
            throw StateError('Too many redirects while navigating to "$to"');
          }
          current = RouteLocation.parse(to);
          useReplace = useReplace || redirectReplace;
          syncHistory = true;
      }
    }
  }

  Guard _runGuards(Navigation<T> nav) {
    for (final guard in List<NavGuard<T>>.of(_guards)) {
      final result = guard(nav);
      if (result is! Allow) return result;
    }
    final routeGuard = nav.match?.route.before;
    return routeGuard == null ? const Allow() : routeGuard(nav);
  }

  RouteLocation? _readBrowserLocation() {
    final uri = Uri.parse(window.location.href);
    final stripped = _stripBase(uri.path);
    if (stripped == null) return null;
    return RouteLocation(path: stripped, queryAll: uri.queryParametersAll, hash: uri.fragment);
  }

  void _writeBrowserUrl(RouteLocation loc, {required bool replace}) {
    final browserUrl = _toBrowserUrl(loc);
    final current = '${window.location.pathname}${window.location.search}${window.location.hash}';
    if (browserUrl == current) return;
    if (replace) {
      window.history.replaceState(null, '', browserUrl);
    } else {
      window.history.pushState(null, '', browserUrl);
    }
  }

  String _toBrowserUrl(RouteLocation loc) => _prependBase(loc.toUrl());

  String _prependBase(String relativeUrl) {
    if (_base.isEmpty) return relativeUrl;
    if (relativeUrl == '/') return _base;
    if (relativeUrl.startsWith('/?') || relativeUrl.startsWith('/#')) {
      return '$_base${relativeUrl.substring(1)}';
    }
    return '$_base$relativeUrl';
  }

  String? _stripBase(String browserPath) {
    final normalized = normalizePath(browserPath);
    if (_base.isEmpty) return normalized;
    if (normalized == _base) return '/';
    if (normalized.startsWith('$_base/')) return normalized.substring(_base.length);
    return null;
  }
}

// --- Internal helpers ---

String _parseBase(String base) {
  if (base.isEmpty || base == '/') return '';
  if (!base.startsWith('/')) {
    throw ArgumentError.value(base, 'base', 'Base path must start with "/"');
  }
  return normalizePath(base);
}

RouteLocation _resolveTarget(String url, {Map<String, Object>? query, String? hash}) {
  final parsed = RouteLocation.parse(url);
  final queryAll = query == null ? parsed.queryAll : Uri(queryParameters: query).queryParametersAll;
  final resolvedHash = hash == null ? parsed.hash : (hash.startsWith('#') ? hash.substring(1) : hash);
  return RouteLocation(path: parsed.path, queryAll: queryAll, hash: resolvedHash);
}

bool _isModifiedClick(MouseEvent e) => e.button != 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey;

bool _leavesApp(Element el) {
  if (el.hasAttribute('download')) return true;
  final target = el.getAttribute('target');
  return target != null && target.isNotEmpty && target != '_self';
}

bool _sameOrigin(Uri a, Uri b) => a.scheme == b.scheme && a.host == b.host && a.port == b.port;
