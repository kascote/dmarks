import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:web/web.dart';

void main() {
  mountAdd($('#add'), AddState(Api(fetchSend)), AddRequest.parse(window.location.search));
}
