import 'entry.dart';

/// The entries of a decoded Pinboard JSON export ([json]): `description` is
/// the title, `extended` the description, `tags` space-separated, `time` ISO
/// 8601, `toread: "yes"` marks it to read. `shared` is ignored.
///
/// Throws [ImportFileError] when the root is not a list of objects.
List<ImportEntry> parsePinboard(Object? json) {
  if (json is! List<Object?>) throw const ImportFileError('Not a Pinboard export: the root is not a list');
  return [
    for (final post in json)
      if (post is Map<String, Object?>)
        ImportEntry(
          url: _string(post['href']),
          title: _string(post['description']),
          description: _string(post['extended']),
          tags: splitTags(post['tags'], RegExp(r'\s+')),
          createdAt: DateTime.tryParse(_string(post['time']))?.toUtc(),
          toRead: post['toread'] == 'yes',
        )
      else
        throw const ImportFileError('Not a Pinboard export: an entry is not an object'),
  ];
}

String _string(Object? value) => value is String ? value : '';
