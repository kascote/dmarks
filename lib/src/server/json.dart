import 'dart:convert';

import 'package:model/model.dart';
import 'package:shelf/shelf.dart';

/// A JSON response. API responses are never cached: they are live data.
Response jsonResponse(int status, Object? body, {Map<String, String> headers = const {}}) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json', 'cache-control': 'no-store', ...headers},
);

/// `{"error": message}` with [status].
Response errorResponse(int status, String message) => jsonResponse(status, ApiError(message).toJson());

/// The request body, decoded. Throws a [FormatException] when it is empty
/// or not JSON.
Future<Object?> readJson(Request request) async {
  final text = await request.readAsString();
  if (text.trim().isEmpty) throw const FormatException('A JSON body is required');
  try {
    return jsonDecode(text);
  } on FormatException {
    throw const FormatException('The body is not valid JSON');
  }
}
