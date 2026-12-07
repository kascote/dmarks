import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'marks.dart';

const _json = {'content-type': 'application/json'};

Response _ok(Object body, {int status = 200}) =>
    Response(status, body: jsonEncode(body), headers: _json);

Response _error(int status, String message) =>
    _ok({'error': message}, status: status);

/// JSON API under `/api/`. [info] is returned as-is by `GET /api/info`.
Handler apiHandler(MarkStore store, Map<String, Object> info) {
  return (Request request) async {
    final segments = request.url.pathSegments.skip(1).toList(); // drop "api"
    return switch ((request.method, segments)) {
      ('GET', ['info']) => _ok(info),
      ('GET', ['marks']) => _ok(store.all()),
      ('POST', ['marks']) => _addMark(store, await request.readAsString()),
      ('DELETE', ['marks', final id]) => _removeMark(store, id),
      _ => _error(404, 'No route for ${request.method} /${request.url.path}'),
    };
  };
}

Response _addMark(MarkStore store, String body) {
  final Object? data;
  try {
    data = jsonDecode(body);
  } on FormatException {
    return _error(400, 'Body is not JSON');
  }
  if (data case {
    'title': String title,
    'url': String url,
  } when title.trim().isNotEmpty && Uri.tryParse(url)?.hasScheme == true) {
    return _ok(store.add(title: title.trim(), url: url.trim()), status: 201);
  }
  return _error(400, 'Expected {"title": "...", "url": "https://..."}');
}

Response _removeMark(MarkStore store, String id) {
  final parsed = int.tryParse(id);
  if (parsed == null || !store.remove(parsed)) {
    return _error(404, 'No mark $id');
  }
  return Response(204);
}
