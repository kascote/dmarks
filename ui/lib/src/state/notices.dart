import 'dart:async';

import 'package:observe/observe.dart';

/// A short message for the toast: what just happened, maybe with one
/// action such as Undo.
final class Notice {
  const new(this.text, {this.action, this.error = false});

  final String text;
  final ({String label, void Function() run})? action;
  final bool error;

  @override
  String toString() => 'Notice($text)';
}

/// The active toast notice and its auto-dismiss timer.
final class Notices {
  new({this.showFor = const Duration(seconds: 6)});

  final Duration showFor;

  final Signal<Notice?> _current = Signal(null);
  Timer? _timer;

  ReadonlySignal<Notice?> get current => _current;

  void show(Notice next) {
    _timer?.cancel();
    _current.value = next;
    _timer = Timer(showFor, () => _current.value = null);
  }

  void error(String message) => show(Notice(message, error: true));

  void dismiss() {
    _timer?.cancel();
    _current.value = null;
  }

  void dispose() => _timer?.cancel();
}
