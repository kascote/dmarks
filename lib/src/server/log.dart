import 'package:shelf/shelf.dart';

import 'json.dart';

/// Logs what is worth reading later, and nothing else (launchd never rotates
/// the log): API requests that did not succeed, refused requests, and
/// errors, which become a 500.
Middleware serverLog(void Function(String line) log) =>
    (inner) => (request) async {
      final what = '${request.method} /${request.url}';
      try {
        final response = await inner(request);
        final status = response.statusCode;
        final api = request.url.pathSegments.firstOrNull == 'api';
        if ((api && (status < 200 || status >= 300)) || status == 403) log('$what $status');
        return response;
      } on Object catch (error, stack) {
        log('$what 500: $error\n$stack');
        return errorResponse(500, 'Internal error');
      }
    };

/// A log that writes each line to [sink], after the time in UTC.
void Function(String line) timestamped(StringSink sink) =>
    (line) => sink.writeln('${DateTime.now().toUtc().toIso8601String()} $line');
