import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

/// The request/reply lifecycle of a reusable modal `<dialog>`: mounts
/// `dialog` in `parent`, answers one [open] at a time through a `Future<T?>`,
/// treats Escape (a native `close`) as cancelling (`null`) without letting a
/// queued `close` from an earlier call cancel a newer one, and removes the
/// element on [dispose].
final class ModalDialog<T> {
  new(Element parent, HTMLDialogElement dialog) : _dialog = dialog {
    parent.appendChild(_dialog);
    scope
      ..add(_remove)
      // Escape closes the dialog; a close queued by an earlier question must
      // not cancel a newer one.
      ..add(on(_dialog, 'close', (_) => _dialog.open ? null : finish(null)));
  }

  final HTMLDialogElement _dialog;
  final Disposer scope = Disposer();
  Completer<T?>? _answer;

  bool get isOpen => _dialog.open;

  /// Cancels any previous call, runs [fill] to populate the dialog, shows it
  /// modally, runs [afterShow] (for focus), and completes when [finish] is
  /// called or Escape closes it.
  Future<T?> open(void Function() fill, {void Function()? afterShow}) {
    finish(null);
    final answer = _answer = Completer<T?>();
    fill();
    _dialog.showModal();
    afterShow?.call();
    return answer.future;
  }

  /// Closes the dialog and completes the active call with [value].
  void finish(T? value) {
    final answer = _answer;
    _answer = null;
    if (_dialog.open) _dialog.close();
    if (answer != null && !answer.isCompleted) answer.complete(value);
  }

  void dispose() {
    finish(null);
    scope.dispose();
  }

  void _remove() => _dialog.remove();
}
