import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/notices.dart';

/// Shows [notices] in [root]: its text, its action button and a close
/// button.
Dispose mountToast(Element root, Notices notices) {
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
            final n = notices.current.value;
            setBoolAttr(root, 'hidden', n == null);
            toggleClass(root, 'error', n?.error ?? false);
            message.textContent = n?.text ?? '';
            action.textContent = n?.action?.label ?? '';
            setBoolAttr(action, 'hidden', n?.action == null);
          }),
        )
        ..add(
          on(action, 'click', (_) {
            final run = notices.current.peek()?.action?.run;
            notices.dismiss();
            run?.call();
          }),
        )
        ..add(on(close, 'click', (_) => notices.dismiss())))
      .dispose;
}
