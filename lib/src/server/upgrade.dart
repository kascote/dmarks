import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import '../db/schema.dart' as schema;
import 'json.dart';

/// Watches for a newer dmarks migrating [db] while this server runs. On
/// the first API request after that, [onNewer] is called (the server then
/// stops, and launchd starts it again with the new binary) and the request
/// gets a 503: this binary no longer knows the schema.
Middleware stopOnNewerSchema(Database db, {required void Function() onNewer, int? known}) =>
    (inner) => (request) {
      if (request.url.pathSegments.firstOrNull == 'api' && db.userVersion > (known ?? schema.migrations.length)) {
        onNewer();
        return errorResponse(503, 'A newer dmarks upgraded the database; this server is stopping');
      }
      return inner(request);
    };
