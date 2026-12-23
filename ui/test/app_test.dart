@TestOn('browser')
library;

import 'dart:async';

import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

void main() {
  late HTMLElement status;
  setUp(() => document.body!.appendChild(status = el('span')));
  tearDown(() => status.remove());

  test('shows connecting, then the server version', () async {
    final info = Completer<ServerInfo>();
    final dispose = mountStatus(status, () => info.future);
    expect(status.textContent, 'connecting…');

    info.complete(const ServerInfo(version: '0.1.0', sqlite: '3.51.0'));
    await pumpEventQueue();
    expect(status.textContent, 'v0.1.0 · SQLite 3.51.0');
    expect(status.classList.contains('error'), isFalse);
    dispose();
  });

  test('says the server is unreachable when loading fails', () async {
    final dispose = mountStatus(status, () => Future.error(StateError('down')));
    await pumpEventQueue();
    expect(status.textContent, 'server unreachable');
    expect(status.classList.contains('error'), isTrue);
    dispose();
  });
}
