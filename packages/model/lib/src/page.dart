/// One page of a query: [items] plus [total], how many match in all.
final class Page<T> {
  const new(this.items, this.total);

  factory fromJson(Map<String, Object?> json, T Function(Map<String, Object?>) item) => switch (json) {
    {'items': final List<Object?> items, 'total': final int total} => Page([
      for (final i in items) item(_object(i)),
    ], total),
    _ => throw FormatException('Not a page', json),
  };

  final List<T> items;
  final int total;

  Map<String, Object?> toJson(Map<String, Object?> Function(T) item) => {
    'items': [for (final i in items) item(i)],
    'total': total,
  };
}

Map<String, Object?> _object(Object? value) =>
    value is Map<String, Object?> ? value : throw FormatException('Not an object', value);
