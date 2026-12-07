class Mark {
  Mark({
    required this.id,
    required this.title,
    required this.url,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String url;
  final DateTime createdAt;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
}

/// Storage for marks. Round 2 adds a SQLite implementation.
abstract interface class MarkStore {
  List<Mark> all();
  Mark add({required String title, required String url});
  bool remove(int id);
}

class InMemoryMarkStore implements MarkStore {
  final _marks = <int, Mark>{};
  var _nextId = 1;

  @override
  List<Mark> all() => _marks.values.toList().reversed.toList();

  @override
  Mark add({required String title, required String url}) {
    final mark = Mark(
      id: _nextId++,
      title: title,
      url: url,
      createdAt: DateTime.now(),
    );
    return _marks[mark.id] = mark;
  }

  @override
  bool remove(int id) => _marks.remove(id) != null;
}
