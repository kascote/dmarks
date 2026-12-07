import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'format.dart';
import 'route.dart';
import 'state.dart';

/// The views as links in [root], each with its count; the current one is
/// marked `aria-current="page"`. A plain click switches view in place;
/// the links stay real (`?view=…`) for a middle click.
Dispose mountNav(Element root, AppState state) {
  final links = {
    for (final v in View.values)
      v: el<HTMLAnchorElement>(
        'a',
        attrs: {
          'href': Route(view: v).toSearch().isEmpty ? '/' : Route(view: v).toSearch(),
          'data-view': v.param,
        },
        children: [
          el('span', classes: ['label'], text: v.label),
          el('span', classes: ['n']),
        ],
      ),
  };
  replaceChildren(root, links.values);
  final scope = Disposer()
    ..add(
      delegate(root, 'click', 'a', (event, link) {
        final e = event as MouseEvent;
        if (e.button != 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
        e.preventDefault();
        final view = View.parse(link.getAttribute('data-view'));
        state.go(state.route.peek().copyWith(view: view));
      }),
    );
  for (final MapEntry(key: view, value: link) in links.entries) {
    final n = link.querySelector('.n')!;
    scope
      ..add(effect(() => setAttr(link, 'aria-current', state.route.value.view == view ? 'page' : null)))
      ..add(bindText(computed(() => _count(view, state.stats.value)), n));
  }
  return scope.dispose;
}

String _count(View view, Stats? stats) {
  final n = stats == null ? null : view.count(stats);
  return n == null || n == 0 ? '' : formatCount(n);
}

/// Shows [AppState.notice] in [root]: its text, its action button and a
/// close button.
Dispose mountToast(Element root, AppState state) {
  final message = el<HTMLElement>('span', classes: ['message']);
  final action = el<HTMLButtonElement>('button', classes: ['action'], attrs: {'type': 'button'});
  final close = el<HTMLButtonElement>(
    'button',
    classes: ['close'],
    attrs: {'type': 'button', 'aria-label': 'Dismiss'},
    text: '×',
  );
  replaceChildren(root, [message, action, close]);
  return (Disposer()
        ..add(
          effect(() {
            final n = state.notice.value;
            setBoolAttr(root, 'hidden', n == null);
            toggleClass(root, 'error', n?.error ?? false);
            message.textContent = n?.text ?? '';
            action.textContent = n?.action?.label ?? '';
            setBoolAttr(action, 'hidden', n?.action == null);
          }),
        )
        ..add(
          on(action, 'click', (_) {
            final run = state.notice.peek()?.action?.run;
            state.dismissNotice();
            run?.call();
          }),
        )
        ..add(on(close, 'click', (_) => state.dismissNotice())))
      .dispose;
}
