import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:web/web.dart';

void main() {
  mountStatus($<HTMLElement>('#status'), () => fetchJson('/api/info'));
}
