import 'dart:async';
import 'dart:js_interop';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'info.dart';

/// Shows the server's version in [target], loaded with [loadInfo]; while
/// loading it says so, and on failure it says the server is unreachable.
///
/// Returns a [Dispose] that stops updating [target].
Dispose mountStatus(HTMLElement target, Future<Object?> Function() loadInfo) {
  final text = Signal('connecting…');
  final failed = Signal(false);
  final scope = Disposer()
    ..add(bindText(text, target))
    ..add(bindClass(failed, target, 'error'));
  unawaited(
    loadInfo().then(
      (json) => text.value = describeInfo(json),
      onError: (Object _) => batch(() {
        text.value = 'server unreachable';
        failed.value = true;
      }),
    ),
  );
  return scope.dispose;
}

/// GETs [url] and returns its JSON body as Dart values. Throws a
/// [StateError] on a non-2xx status.
Future<Object?> fetchJson(String url) async {
  final response = await window.fetch(url.toJS).toDart;
  if (!response.ok) throw StateError('GET $url: ${response.status}');
  return (await response.json().toDart).dartify();
}
