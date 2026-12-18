/// dmarks domain types, shared by the server, the CLI and the web UI.
///
/// Pure Dart: no `dart:io`, no `sqlite3`, no `package:web`, so every side
/// can import it.
library;

export 'src/alike.dart';
export 'src/api.dart';
export 'src/bookmark.dart';
export 'src/bulk.dart';
export 'src/errors.dart';
export 'src/json_body.dart';
export 'src/page.dart';
export 'src/query.dart';
export 'src/tag.dart';
export 'src/url.dart';
