// The reactive graph: signals (sources), computeds (both) and effects
// (observers).
//
// Writes push a cheap "maybe changed" mark through the graph and queue the
// affected effects; values are pulled lazily. Every source carries a version
// number that changes only when its value changes, so an observer decides
// whether to re-run by comparing the versions it saw last time.

/// A callback that releases a resource: stops an effect, removes a listener.
typedef Dispose = void Function();

/// A value that can be read and tracked, but not written.
///
/// Reading [value] inside a [computed] or an [effect] records a dependency;
/// [peek] reads without recording one.
abstract interface class ReadonlySignal<T> {
  /// The current value. Records a dependency when read inside a [computed]
  /// or an [effect].
  T get value;

  /// The current value, without recording a dependency.
  T peek();
}

/// The observer currently collecting dependencies, if any.
_Observer? _current;

/// Bumped on every signal write; lets an unchanged graph skip all checks.
int _globalVersion = 0;

int _batchDepth = 0;
bool _flushing = false;
final Set<_Effect> _queue = <_Effect>{};

/// Upper bound on runs of one effect in one flush; exceeded only by a cycle
/// such as an effect that writes a signal it reads.
const int _maxRunsPerEffect = 100;

mixin _Source {
  final Set<_Observer> _observers = <_Observer>{};
  int _version = 0;

  /// Brings the value up to date (only computeds have work to do).
  void _refresh() {}

  void _addObserver(_Observer o) => _observers.add(o);

  void _removeObserver(_Observer o) => _observers.remove(o);

  void _track() => _current?._tracking?.putIfAbsent(this, () => _version);

  void _notifyObservers() {
    for (final o in _observers.toList()) {
      o._notify();
    }
  }
}

abstract class _Observer {
  /// Sources read during the last run, with the version seen.
  Map<_Source, int> _sources = <_Source, int>{};

  /// Sources being collected during the current run.
  Map<_Source, int>? _tracking;

  /// A source this observer depends on may have changed.
  void _notify();

  /// Whether any source changed since the last run.
  bool _sourcesChanged() {
    for (final MapEntry(key: source, value: seen) in _sources.entries) {
      source._refresh();
      if (source._version != seen) return true;
    }
    return false;
  }

  /// Runs [body] while recording the sources it reads.
  R _collect<R>(R Function() body) {
    final previous = _current;
    _current = this;
    _tracking = <_Source, int>{};
    try {
      return body();
    } finally {
      _current = previous;
    }
  }

  /// Replaces [_sources] with what [_collect] gathered; when [subscribed],
  /// moves the subscriptions along with it.
  void _commitSources({required bool subscribed}) {
    final next = _tracking!;
    _tracking = null;
    if (subscribed) {
      for (final s in _sources.keys) {
        if (!next.containsKey(s)) s._removeObserver(this);
      }
      for (final s in next.keys) {
        if (!_sources.containsKey(s)) s._addObserver(this);
      }
    }
    _sources = next;
  }

  void _unsubscribeAll() {
    for (final s in _sources.keys) {
      s._removeObserver(this);
    }
  }
}

/// A writable reactive value.
///
/// Writing a value that is `==` to the current one does nothing. Values are
/// compared, not watched: mutating a list in place does not notify; assign a
/// new list instead.
///
/// ```dart
/// final count = Signal(0);
/// count.value++;
/// ```
class Signal<T> with _Source implements ReadonlySignal<T> {
  /// Creates a signal holding [initial].
  new(T initial) : _value = initial;

  T _value;

  @override
  T get value {
    _track();
    return _value;
  }

  /// Sets the value and notifies dependents, unless [next] `==` the current
  /// value. Dependent effects run synchronously, or at the end of the
  /// enclosing [batch].
  set value(T next) {
    if (next == _value) return;
    _value = next;
    _version++;
    _globalVersion++;
    _batchDepth++;
    try {
      _notifyObservers();
    } finally {
      _batchDepth--;
    }
    if (_batchDepth == 0) _flush();
  }

  @override
  T peek() => _value;

  /// Sets the value to `update(current)`.
  void update(T Function(T current) update) => value = update(_value);

  @override
  String toString() => 'Signal($_value)';
}

/// Creates a read-only value derived from other signals.
///
/// [compute] runs lazily, on the first read and again on a read after one of
/// the signals it read last time has changed. Its result is cached. If the
/// result `==` the previous one, dependents are not notified.
///
/// If [compute] throws, the error is cached like a value: every read
/// rethrows it until one of the signals read before the throw changes.
///
/// A computed that nothing observes holds no subscriptions, so it can be
/// dropped without disposal.
ReadonlySignal<T> computed<T>(T Function() compute) => _Computed<T>(compute);

class _Computed<T> extends _Observer with _Source implements ReadonlySignal<T> {
  new(this._compute);

  final T Function() _compute;
  late T _value;
  Object? _error;
  StackTrace? _errorStack;
  bool _initialized = false;
  bool _dirty = true;
  bool _computing = false;
  int _seenGlobal = -1;

  bool get _subscribed => _observers.isNotEmpty;

  @override
  T get value {
    _refresh();
    _track();
    return _read();
  }

  @override
  T peek() {
    _refresh();
    return _read();
  }

  T _read() {
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error, _errorStack!);
    return _value;
  }

  @override
  void _refresh() {
    if (_computing) {
      throw StateError('Cycle detected: a computed reads its own value.');
    }
    if (!_initialized) return _recompute();
    if (_subscribed && !_dirty) return;
    if (_seenGlobal == _globalVersion || !_sourcesChanged()) {
      _dirty = false;
      _seenGlobal = _globalVersion;
      return;
    }
    _recompute();
  }

  /// Runs [_compute]. A throw is cached as the result; the sources read up
  /// to the throw are kept, so a change to any of them retries.
  void _recompute() {
    _computing = true;
    late final T next;
    Object? error;
    StackTrace? stack;
    try {
      next = _collect(_compute);
    } on Object catch (e, s) {
      error = e;
      stack = s;
    } finally {
      _computing = false;
    }
    _commitSources(subscribed: _subscribed);
    if (error != null) {
      _error = error;
      _errorStack = stack;
      _version++;
    } else if (!_initialized || _error != null || next != _value) {
      _error = null;
      _errorStack = null;
      _value = next;
      _version++;
    }
    _initialized = true;
    _dirty = false;
    _seenGlobal = _globalVersion;
  }

  @override
  void _notify() {
    if (_dirty) return;
    _dirty = true;
    _notifyObservers();
  }

  @override
  void _addObserver(_Observer o) {
    if (_observers.isEmpty) {
      // Becoming observed: bring the value up to date, then listen.
      _refresh();
      for (final s in _sources.keys) {
        s._addObserver(this);
      }
    }
    super._addObserver(o);
  }

  @override
  void _removeObserver(_Observer o) {
    super._removeObserver(o);
    if (_observers.isEmpty) _unsubscribeAll();
  }

  @override
  String toString() => switch ((_initialized, _error)) {
    (false, _) => 'computed(<pending>)',
    (true, final Object error) => 'computed(<error: $error>)',
    _ => 'computed($_value)',
  };
}

/// Runs [body] now, and again whenever a signal it read changes.
///
/// Dependencies are re-collected on every run, so branches that stop reading
/// a signal stop depending on it. Runs triggered by writes happen
/// synchronously after the write (or after the outermost [batch]), once per
/// effect however many of its sources changed, and only if a source's value
/// actually changed.
///
/// Returns a [Dispose] that stops the effect; add it to a `Disposer`.
/// If [body] throws on its first run (or the effect cycles before settling),
/// the effect is disposed and the error rethrown; nothing leaks.
Dispose effect(void Function() body) {
  final e = _Effect(body);
  try {
    e._run();
    if (_batchDepth == 0) _flush();
  } on Object {
    e._dispose();
    rethrow;
  }
  return e._dispose;
}

class _Effect extends _Observer {
  new(this._body);

  final void Function() _body;
  bool _disposed = false;

  void _run() {
    final startVersion = _globalVersion;
    try {
      _collect(_body);
    } finally {
      _commitSources(subscribed: !_disposed);
    }
    // A write during the run, after the value was read, reached no
    // subscription of ours yet: catch up.
    if (startVersion != _globalVersion && !_disposed && _sourcesChanged()) {
      _queue.add(this);
    }
  }

  @override
  void _notify() {
    if (!_disposed) _queue.add(this);
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _queue.remove(this);
    _unsubscribeAll();
    _sources = <_Source, int>{};
  }
}

/// Runs [body] and delays effects until it returns, so several writes cause
/// at most one run of each affected effect. Batches nest; effects run when
/// the outermost one ends. Returns [body]'s result.
///
/// If [body] throws, pending effects still run and [body]'s error is the one
/// rethrown, even if an effect throws too.
T batch<T>(T Function() body) {
  _batchDepth++;
  final T result;
  try {
    result = body();
  } on Object {
    _endBatch(quiet: true);
    rethrow;
  }
  _endBatch(quiet: false);
  return result;
}

void _endBatch({required bool quiet}) {
  _batchDepth--;
  if (_batchDepth != 0) return;
  try {
    _flush();
  } on Object {
    if (!quiet) rethrow;
  }
}

/// Runs [body] without recording any signal it reads as a dependency of the
/// enclosing [computed] or [effect]. Returns [body]'s result.
T untracked<T>(T Function() body) {
  final previous = _current;
  _current = null;
  try {
    return body();
  } finally {
    _current = previous;
  }
}

/// Runs queued effects until none is left. An effect that keeps re-queueing
/// itself (a cycle) is dropped from this flush with a [StateError]; the others
/// still run. The first error is rethrown at the end.
void _flush() {
  if (_flushing) return;
  _flushing = true;
  final errors = _FirstError();
  final runs = <_Effect, int>{};
  try {
    while (_queue.isNotEmpty) {
      final e = _queue.first;
      _queue.remove(e);
      if (e._disposed) continue;
      final count = runs[e] = (runs[e] ?? 0) + 1;
      if (count > _maxRunsPerEffect) {
        errors.keep(StateError('Effect did not settle: an effect cycle?'));
        continue;
      }
      errors.guard(() {
        if (e._sourcesChanged()) e._run();
      });
    }
  } finally {
    _flushing = false;
  }
  errors.rethrowIfAny();
}

/// Collects the first of several errors so that a loop can finish first.
class _FirstError {
  Object? _error;
  StackTrace? _stack;

  void keep(Object error, [StackTrace? stack]) {
    if (_error != null) return;
    _error = error;
    _stack = stack ?? StackTrace.current;
  }

  void guard(void Function() body) {
    try {
      body();
    } on Object catch (error, stack) {
      keep(error, stack);
    }
  }

  void rethrowIfAny() {
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error, _stack!);
  }
}
