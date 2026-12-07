import 'package:shelf/shelf.dart';

import 'src/api.dart';
import 'src/assets.dart';
import 'src/marks.dart';
import 'src/static_handler.dart';

export 'src/assets.dart' show AssetSource, DirectoryAssets, EmbeddedAssets;
export 'src/marks.dart' show InMemoryMarkStore, MarkStore;

const version = '0.1.0';

/// The whole app: `/api/...` goes to the JSON API, everything else to the
/// web UI in [assets].
Handler appHandler({required AssetSource assets, required MarkStore store}) {
  final api = apiHandler(store, {
    'version': version,
    'assets': assets.description,
  });
  final site = staticHandler(assets);
  return (Request request) {
    final first = request.url.pathSegments.firstOrNull;
    return first == 'api' ? api(request) : site(request);
  };
}
