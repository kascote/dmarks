import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/state.dart';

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
