import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:model/model.dart';
import 'package:web/web.dart';

import 'state/api.dart';

/// [Send] over the browser's `fetch`, to the server the page came from.
/// Bodies go out as JSON with `Content-Type: application/json` (the server
/// refuses writes without it). A server that cannot be reached is an
/// [ApiException] with status 0.
Future<Reply> fetchSend(ApiRequest request) async {
  final abort = AbortController();
  unawaited(request.cancel?.then((_) => abort.abort()));
  final headers = Headers()..set('accept', 'application/json');
  final hasBody = request.method != 'GET' && request.method != 'DELETE';
  if (hasBody) headers.set('content-type', 'application/json');
  final init = RequestInit(
    method: request.method,
    headers: headers,
    body: hasBody ? jsonEncode(request.body ?? const <String, Object?>{}).toJS : null,
    signal: abort.signal,
  );
  try {
    final response = await window.fetch(request.path.toJS, init).toDart;
    final text = (await response.text().toDart).toDart;
    return (status: response.status, body: text.trim().isEmpty ? null : jsonDecode(text));
  } on FormatException {
    throw const ApiException(0, ApiError('The server sent something that is not JSON'));
  } on Object {
    if (abort.signal.aborted) throw const Cancelled();
    throw const ApiException(0, ApiError('The server cannot be reached'));
  }
}
