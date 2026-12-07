import 'core.dart';

/// Owns a set of [Dispose] callbacks and releases them together.
///
/// Typical owner: a pane or widget that adds every effect and listener it
/// creates, and calls [dispose] when it goes away.
///
/// ```dart
/// final scope = Disposer()..add(effect(() => print(count.value)));
/// scope.dispose(); // the effect stops
/// ```
class Disposer {
  final List<Dispose> _callbacks = <Dispose>[];
  bool _disposed = false;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Registers [callback] to run on [dispose] and returns it.
  ///
  /// If this disposer is already disposed, [callback] runs immediately.
  Dispose add(Dispose callback) {
    if (_disposed) {
      callback();
    } else {
      _callbacks.add(callback);
    }
    return callback;
  }

  /// Runs every registered callback, most recently added first, then forgets
  /// them. Later calls do nothing. If callbacks throw, the rest still run and
  /// the first error is rethrown at the end.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _release();
  }

  /// Runs and forgets the registered callbacks but keeps the disposer usable,
  /// for owners that rebuild their content (such as a re-rendered list).
  void clear() => _release();

  void _release() {
    final callbacks = _callbacks.reversed.toList();
    _callbacks.clear();
    Object? firstError;
    StackTrace? firstStack;
    for (final callback in callbacks) {
      try {
        callback();
      } on Object catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }
    if (firstError != null) Error.throwWithStackTrace(firstError, firstStack!);
  }
}
