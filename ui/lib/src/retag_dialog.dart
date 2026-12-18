import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'format.dart';
import 'state.dart';

/// What happens to one tag of the bookmarks being changed.
enum _Plan { keep, on, off }

final class _Row {
  new(this.name, this.had, {this.isNew = false}) : plan = isNew ? _Plan.on : _Plan.keep;

  final String name;

  /// How many of the bookmarks have it now.
  final int had;
  final bool isNew;
  _Plan plan;

  int after(int n) => switch (plan) {
    _Plan.keep => had,
    _Plan.on => n,
    _Plan.off => 0,
  };
}

/// A modal `<dialog>` for the tags of the checked bookmarks: every tag on
/// any of them, with how many have it. Clicking a tag puts it on all of
/// them, again takes it off all, and again leaves it as it was (a tag on
/// all of them only comes off or stays). A new name goes on all. A line
/// says what will change; the button (or Ctrl/⌘ Enter) applies it.
class RetagDialog {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent, this._state) {
    parent.appendChild(_dialog);
    _scope
      ..add(() => _dialog.remove())
      ..add(delegate(_list, 'click', 'button[data-tag]', (_, b) => _cycle(b.getAttribute('data-tag')!)))
      ..add(on(_input, 'keydown', (e) => _inputKey(e as KeyboardEvent)))
      ..add(on(_input, 'input', (_) => _error.textContent = ''))
      ..add(on(_dialog, 'keydown', (e) => _dialogKey(e as KeyboardEvent)))
      ..add(on(_ok, 'click', (_) => _apply()))
      ..add(on(_cancel, 'click', (_) => _finish(null)))
      ..add(on(_dialog, 'close', (_) => _dialog.open ? null : _finish(null)));
  }

  final AppState _state;
  late final HTMLDialogElement _dialog = el(
    'dialog',
    classes: ['retag'],
    attrs: {'aria-labelledby': 'retag-title'},
    children: [
      _title,
      _hint,
      _input,
      _names,
      _error,
      _list,
      _summary,
      el('div', classes: ['buttons'], children: [_cancel, _ok]),
    ],
  );
  final HTMLElement _title = el('h2', id: 'retag-title');
  final HTMLElement _hint = el('p', classes: ['hint']);
  final HTMLInputElement _input = el(
    'input',
    attrs: {
      'type': 'text',
      'placeholder': 'Add a tag',
      'list': 'retag-names',
      'autocomplete': 'off',
      'spellcheck': 'false',
    },
  );
  final HTMLElement _names = el('datalist', id: 'retag-names');
  final HTMLElement _error = el('p', classes: ['form-error'], attrs: {'role': 'alert'});
  final HTMLElement _list = el('div', classes: ['retag-tags'], attrs: {'role': 'group', 'aria-label': 'Tags'});
  final HTMLElement _summary = el('p', classes: ['summary'], attrs: {'aria-live': 'polite'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _ok = el('button', classes: ['primary'], attrs: {'type': 'button'});
  final Disposer _scope = Disposer();
  Completer<({List<String> add, List<String> remove})?>? _answer;
  List<_Row> _rows = [];
  int _n = 0;

  bool get isOpen => _dialog.open;

  /// Asks what to do with the tags of the checked bookmarks, then does it.
  Future<void> open() async {
    final checks = _state.checks;
    if (!checks.any.peek() || isOpen) return;
    final tags = checks.every.peek() ? _state.shownTags.peek() : tagsAmong(checks.listed());
    final answer = await ask(tags, checks.count.peek());
    if (answer != null) await _state.retagChecked(add: answer.add, remove: answer.remove);
  }

  /// Asks what to do with [tags], each with how many of [n] bookmarks have
  /// it; completes with the tags to add and to remove, or `null` when
  /// cancelled.
  Future<({List<String> add, List<String> remove})?> ask(List<Tag> tags, int n) {
    _finish(null);
    final answer = _answer = Completer();
    _n = n;
    _rows = [for (final t in tags) _Row(t.name, t.count)];
    final some = n == 1 ? 'it' : 'all ${formatCount(n)}';
    _title.textContent = n == 1 ? 'Tags of 1 bookmark' : 'Tags of ${formatCount(n)} bookmarks';
    _hint.textContent = 'Click a tag to put it on $some, again to take it off, again to leave it as it was.';
    setAttr(_input, 'aria-label', 'Add a tag to $some');
    _input.value = '';
    _error.textContent = '';
    replaceChildren(_names, [
      for (final t in _state.tags.peek()) el('option', attrs: {'value': t.name}),
    ]);
    replaceChildren(_list, [for (final r in _rows) _rowButton(r)]);
    _update();
    _dialog.showModal();
    focus(_input);
    return answer.future;
  }

  HTMLElement _rowButton(_Row r) {
    final b = el<HTMLElement>(
      'button',
      classes: ['trow'],
      attrs: {'type': 'button', 'role': 'checkbox', 'data-tag': r.name},
      children: [
        el('span', classes: ['box'], attrs: {'aria-hidden': 'true'}),
        el('span', classes: ['name'], text: r.name),
        el('span', classes: ['of']),
        el('span', classes: ['delta']),
      ],
    );
    _paint(b, r);
    return b;
  }

  void _paint(HTMLElement b, _Row r) {
    final after = r.after(_n);
    final state = after == _n
        ? 'true'
        : after == 0
        ? 'false'
        : 'mixed';
    final delta = after - r.had;
    setAttr(b, 'aria-checked', state);
    setAttr(b, 'data-plan', r.plan.name);
    $<HTMLElement>('.of', within: b).textContent = r.isNew ? 'new' : '${formatCount(after)} of ${formatCount(_n)}';
    $<HTMLElement>('.delta', within: b).textContent = delta > 0
        ? '+$delta'
        : delta < 0
        ? '−${-delta}'
        : '';
  }

  void _cycle(String name) {
    final r = _rows.firstWhere((r) => r.name == name);
    final b = _list.querySelector('[data-tag="${_quoted(name)}"]')! as HTMLElement;
    if (r.isNew) {
      _rows.remove(r);
      b.remove();
      focus(_input);
    } else {
      r.plan = switch (r.plan) {
        _Plan.keep => r.had >= _n ? _Plan.off : _Plan.on,
        _Plan.on => _Plan.off,
        _Plan.off => _Plan.keep,
      };
      _paint(b, r);
    }
    _update();
  }

  static String _quoted(String name) => name.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

  void _inputKey(KeyboardEvent e) {
    if (e.key != 'Enter' || e.isComposing || e.ctrlKey || e.metaKey) return;
    e.preventDefault();
    _add();
  }

  void _dialogKey(KeyboardEvent e) {
    if (e.key == 'Enter' && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      _apply();
    }
  }

  /// Puts the typed tag on all of them: a new row, or one already there.
  void _add() {
    final typed = _input.value.trim();
    if (typed.isEmpty) return;
    final String name;
    try {
      name = normalizeTag(typed);
    } on InvalidTag catch (error) {
      _error.textContent = error.message;
      return;
    }
    final there = _rows.where((r) => r.name == name).firstOrNull;
    if (there != null) {
      there.plan = _Plan.on;
      _paint(_list.querySelector('[data-tag="${_quoted(name)}"]')! as HTMLElement, there);
    } else {
      final r = _Row(name, 0, isNew: true);
      _rows.add(r);
      _list.appendChild(_rowButton(r));
    }
    _input.value = '';
    _update();
  }

  List<_Row> _planned(_Plan plan) => [
    for (final r in _rows)
      if (r.plan == plan && r.after(_n) != r.had) r,
  ];

  void _update() {
    final adds = _planned(_Plan.on);
    final removes = _planned(_Plan.off);
    _summary.textContent = describeRetag(
      [for (final r in adds) (r.name, _n - r.had)],
      [for (final r in removes) (r.name, r.had)],
    );
    _ok
      ..textContent = _n == 1 ? 'Change 1 bookmark' : 'Change ${formatCount(_n)} bookmarks'
      ..disabled = adds.isEmpty && removes.isEmpty;
  }

  void _apply() {
    if (_ok.disabled) return;
    _finish((add: [for (final r in _planned(_Plan.on)) r.name], remove: [for (final r in _planned(_Plan.off)) r.name]));
  }

  void _finish(({List<String> add, List<String> remove})? value) {
    final answer = _answer;
    _answer = null;
    if (_dialog.open) _dialog.close();
    if (answer != null && !answer.isCompleted) answer.complete(value);
  }

  void dispose() {
    _finish(null);
    _scope.dispose();
  }
}

/// The tags on [marks], with how many of them have each, most first.
List<Tag> tagsAmong(List<Bookmark> marks) {
  final counts = <String, int>{};
  for (final b in marks) {
    for (final t in b.tags) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
  }
  final names = counts.keys.toList()
    ..sort((a, b) => counts[a] == counts[b] ? a.compareTo(b) : counts[b]!.compareTo(counts[a]!));
  return [for (final n in names) Tag(n, counts[n]!)];
}
