/// Reads a JSON object sent as a request body, strictly: every key must be
/// one of `allowed`, and each value must have the type asked for. Any
/// mistake is a [FormatException] whose message names the field.
final class JsonBody {
  new(Object? json, Set<String> allowed, {required String what})
    : _json = json is Map<String, Object?> ? json : throw FormatException('$what must be a JSON object') {
    for (final key in _json.keys) {
      if (!allowed.contains(key)) throw FormatException('Unknown field "$key" in $what');
    }
  }

  final Map<String, Object?> _json;

  /// Whether [key] is there (with any value, `null` included).
  bool has(String key) => _json.containsKey(key);

  String? string(String key) => _get<String>(key, 'a string');

  bool? boolean(String key) => _get<bool>(key, 'true or false');

  List<String>? strings(String key) {
    final list = _get<List<Object?>>(key, 'a list of strings');
    if (list == null) return null;
    return [
      for (final item in list)
        if (item is String) item else throw FormatException('"$key" must be a list of strings'),
    ];
  }

  List<int>? ints(String key) {
    final list = _get<List<Object?>>(key, 'a list of whole numbers');
    if (list == null) return null;
    return [
      for (final item in list)
        if (item is int) item else throw FormatException('"$key" must be a list of whole numbers'),
    ];
  }

  Map<String, Object?>? object(String key) => _get<Map<String, Object?>>(key, 'a JSON object');

  /// Absent is `null`; present, it must be a [T] (never `null`).
  T? _get<T>(String key, String type) {
    if (!_json.containsKey(key)) return null;
    final value = _json[key];
    return value is T ? value : throw FormatException('"$key" must be $type');
  }
}
