import 'package:model/model.dart';

import '../db/store.dart';

/// What the CLI and the HTTP API call: every URL goes through
/// `canonicalUrl` and every tag through `normalizeTag` here, and every
/// broken rule is a [DmarksException].
final class Bookmarks {
  new(this._store);

  final Store _store;

  /// Runs [body] in one transaction (rolled back if it throws).
  T transaction<T>(T Function() body) => _store.transaction(body);

  /// Throws [InvalidUrl], [UnsupportedScheme], [InvalidTag], or
  /// [BookmarkExists] when the URL is already there (in the trash too).
  Bookmark add(NewBookmark draft) => _store.insert(
    NewBookmark(
      url: canonicalUrl(draft.url),
      title: draft.title.trim(),
      description: draft.description.trim(),
      tags: normalizeTags(draft.tags),
      toRead: draft.toRead,
      favorite: draft.favorite,
      createdAt: draft.createdAt,
    ),
  );

  /// Throws [BookmarkNotFound].
  Bookmark get(BookmarkId id) => _store.get(id);

  /// The bookmark with [url] (in any form `canonicalUrl` accepts), if any.
  Bookmark? findByUrl(String url) => _store.findByUrl(canonicalUrl(url));

  /// Throws [BookmarkNotFound], the URL errors of [add], or
  /// [BookmarkExists] when another bookmark has the new URL (never a
  /// merge).
  Bookmark update(BookmarkId id, BookmarkPatch patch) => _store.update(
    id,
    BookmarkPatch(
      url: patch.url == null ? null : canonicalUrl(patch.url!),
      title: patch.title?.trim(),
      description: patch.description?.trim(),
      toRead: patch.toRead,
      favorite: patch.favorite,
    ),
  );

  /// Moves a bookmark to the trash. A deleted bookmark is how a URL is
  /// refused: imports leave it alone.
  Bookmark delete(BookmarkId id) => _store.setDeleted(id, deleted: true);

  Bookmark restore(BookmarkId id) => _store.setDeleted(id, deleted: false);

  /// Forgets a bookmark completely: a later import that has its URL brings
  /// it back as new.
  void purge(BookmarkId id) => _store.purge(id);

  Bookmark addTags(BookmarkId id, Iterable<String> tags) => _store.addTags(id, normalizeTags(tags));

  Bookmark removeTags(BookmarkId id, Iterable<String> tags) => _store.removeTags(id, normalizeTags(tags));

  /// Renames a tag; renaming onto an existing tag merges the two.
  void renameTag(String from, String to) => _store.renameTag(normalizeTag(from), normalizeTag(to));

  void deleteTag(String name) => _store.deleteTag(normalizeTag(name));

  List<Tag> tags() => _store.tags();

  /// Throws [InvalidQuery] for a limit outside 1–500 or a negative offset,
  /// [InvalidTag] for a tag filter that is not a valid name.
  Page<Bookmark> query(BookmarkQuery query) {
    if (query.limit < 1 || query.limit > BookmarkQuery.maxLimit) {
      throw const InvalidQuery('limit must be from 1 to ${BookmarkQuery.maxLimit}');
    }
    if (query.offset < 0) throw const InvalidQuery('offset must not be negative');
    return _store.query(
      BookmarkQuery(
        text: query.text,
        tags: normalizeTags(query.tags),
        tagMatch: query.tagMatch,
        state: query.state,
        invalid: query.invalid,
        toRead: query.toRead,
        favorite: query.favorite,
        sort: query.sort,
        limit: query.limit,
        offset: query.offset,
      ),
    );
  }
}
