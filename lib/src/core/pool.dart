import 'dart:async';

/// Runs [task] on each of [items], at most [width] at a time and at most one
/// at a time per [key] (a host, so no site gets two requests at once). Items
/// start in order, except that one whose key is busy waits and the next
/// free one goes first.
///
/// Once [stop] returns `true`, no more items start; the running ones finish.
/// If a task throws, no more items start either, and the returned future
/// completes with the first error once the running ones are done.
Future<void> runPool<T>(
  Iterable<T> items,
  Future<void> Function(T item) task, {
  required int width,
  required Object? Function(T item) key,
  bool Function()? stop,
}) {
  final waiting = items.toList();
  final busy = <Object?>{};
  final done = Completer<void>();
  var running = 0;
  (Object, StackTrace)? failure;

  void pump() {
    if (failure != null || (stop?.call() ?? false)) waiting.clear();
    while (running < width) {
      final next = waiting.indexWhere((item) => !busy.contains(key(item)));
      if (next < 0) break;
      final item = waiting.removeAt(next);
      final k = key(item);
      busy.add(k);
      running++;
      unawaited(
        Future.sync(() => task(item))
            .catchError((Object e, StackTrace s) {
              failure ??= (e, s);
            })
            .whenComplete(() {
              busy.remove(k);
              running--;
              pump();
            }),
      );
    }
    if (running > 0 || done.isCompleted) return;
    if (failure case (final e, final s)) {
      done.completeError(e, s);
    } else {
      done.complete();
    }
  }

  pump();
  return done.future;
}
