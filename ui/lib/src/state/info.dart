/// The status line for the body of `GET /api/info`, such as
/// `v0.1.0 · SQLite 3.51.0`.
///
/// Throws a [FormatException] when [json] is not that shape.
String describeInfo(Object? json) {
  if (json case {'version': final String version, 'sqlite': final String sqlite}) {
    return 'v$version · SQLite $sqlite';
  }
  throw FormatException('Unexpected /api/info body: $json');
}
