import 'package:model/model.dart';

import 'api.dart';

/// What the edit form changes on a bookmark: [patch] holds only the fields
/// that differ; tags are added and removed one call at a time.
final class Edit {
  /// Compares [original] with the form's values. Text is trimmed; [tags]
  /// are normalized (throws [InvalidTag]). The URL is compared as typed:
  /// the server canonicalizes it. A `null` [toRead] or [favorite] leaves
  /// that flag alone.
  factory between(
    Bookmark original, {
    required String url,
    required String title,
    required String description,
    required Iterable<String> tags,
    bool? toRead,
    bool? favorite,
  }) {
    final names = normalizeTags(tags);
    final u = url.trim();
    final t = title.trim();
    final d = description.trim();
    return Edit._(
      BookmarkPatch(
        url: _changed(u, original.url),
        title: _changed(t, original.title),
        description: _changed(d, original.description),
        toRead: _changed(toRead, original.toRead),
        favorite: _changed(favorite, original.favorite),
      ),
      added: [
        for (final n in names)
          if (!original.tags.contains(n)) n,
      ],
      removed: [
        for (final n in original.tags)
          if (!names.contains(n)) n,
      ],
    );
  }

  const new _(this.patch, {required this.added, required this.removed});

  final BookmarkPatch patch;
  final List<String> added;
  final List<String> removed;

  bool get isEmpty => patch.toJson().isEmpty && added.isEmpty && removed.isEmpty;

  /// Sends the changes for [id] and returns the bookmark as it ends up
  /// (`null` when there was nothing to send). The fields go first, so a URL
  /// conflict stops the save before any tag changes.
  Future<Bookmark?> save(Api api, BookmarkId id) async {
    Bookmark? result;
    if (patch.toJson().isNotEmpty) result = await api.update(id, patch);
    if (added.isNotEmpty) result = await api.addTags(id, added);
    for (final tag in removed) {
      result = await api.removeTag(id, tag);
    }
    return result;
  }
}

/// [value] when it differs from [original], else `null` (no change).
T? _changed<T extends Object>(T? value, T original) => value == original ? null : value;
