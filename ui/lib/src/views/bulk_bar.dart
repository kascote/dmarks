import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/format.dart';
import '../state/route.dart';
import '../state/state.dart';

/// The bar at the foot of the list while bookmarks are checked: how many,
/// a button to check every bookmark that matches (past those listed), and
/// what to do with them: tags ([onRetag] asks how), favorite, to read,
/// trash, or in the trash restore; and Clear. Each button names its key.
///
/// The buttons are built once and only relabelled, so focus stays on one
/// while the list loads again after it.
Dispose mountBulkBar(HTMLElement bar, AppState state, {required void Function() onRetag}) {
  final count = el<HTMLElement>('strong');
  final every = _button('every', '');
  final retag = _button('retag', 'Tags…', key: '#');
  final favorite = _button('favorite', '', key: 'f');
  final toRead = _button('toread', '', key: 't');
  final trash = _button('trash', 'Move to trash', key: 'd');
  final restore = _button('restore', 'Restore', key: 'r');
  final clear = _button('clear', 'Clear', key: 'Esc');
  setAttr(bar, 'role', 'toolbar');
  setAttr(bar, 'aria-label', 'The checked bookmarks');
  replaceChildren(bar, [
    count,
    every,
    el('span', classes: ['gap']),
    retag,
    favorite,
    toRead,
    trash,
    restore,
    clear,
  ]);

  void counts() {
    final checks = state.checks;
    final n = checks.count.value;
    final total = state.total.value;
    setBoolAttr(bar, 'hidden', n == 0);
    count.textContent = checks.every.value ? 'All ${formatCount(n)} checked' : '${formatCount(n)} checked';
    _label(every, 'Check all ${formatCount(total)}');
    setBoolAttr(every, 'hidden', checks.every.value || n >= total);
  }

  /// Favorite and To read undo themselves when every one checked has it.
  void toggles() {
    final on = state.checks.ids.value;
    final listed = [
      for (final b in state.items.value)
        if (on.contains(b.id)) b,
    ];
    bool all(bool Function(Bookmark) has) => listed.isNotEmpty && listed.every(has);
    _label(favorite, all((b) => b.favorite) ? 'Unfavorite' : 'Favorite');
    _label(toRead, all((b) => b.toRead) ? 'Mark as read' : 'To read');
  }

  /// In the trash the checked can only be restored.
  void trashMode() {
    final inTrash = state.route.value.view == View.trash;
    for (final b in [retag, favorite, toRead, trash]) {
      setBoolAttr(b, 'hidden', inTrash);
    }
    setBoolAttr(restore, 'hidden', !inTrash);
  }

  return (Disposer()
        ..add(effect(counts))
        ..add(effect(toggles))
        ..add(effect(trashMode))
        ..add(
          delegate(bar, 'click', 'button[data-bulk]', (_, b) => _act(state, b.getAttribute('data-bulk')!, onRetag)),
        ))
      .dispose;
}

void _act(AppState state, String action, void Function() onRetag) {
  switch (action) {
    case 'every':
      state.checks.checkEvery();
    case 'retag':
      onRetag();
    case 'favorite':
      unawaited(state.favoriteChecked());
    case 'toread':
      unawaited(state.toReadChecked());
    case 'trash':
      unawaited(state.trashChecked());
    case 'restore':
      unawaited(state.restoreChecked());
    case 'clear':
      state.checks.clear();
  }
}

HTMLButtonElement _button(String action, String label, {String? key}) {
  final b = el<HTMLButtonElement>('button', classes: [action], attrs: {'type': 'button', 'data-bulk': action});
  if (key != null) setAttr(b, 'data-key', key);
  _label(b, label);
  return b;
}

/// Sets [b]'s text to [label], followed by its key, if it has one.
void _label(HTMLButtonElement b, String label) {
  final key = b.getAttribute('data-key');
  if (b.getAttribute('data-label') == label) return;
  setAttr(b, 'data-label', label);
  replaceChildren(b, [text(label), if (key != null) el('kbd', text: key)]);
}
