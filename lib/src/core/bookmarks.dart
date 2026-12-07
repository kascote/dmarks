import 'package:model/model.dart';

import '../db/store.dart';
import '../import/entry.dart';
import '../import/summary.dart';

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

  /// Imports [entries] in one transaction, each with [tags] added. An
  /// import only adds, never overrides:
  ///
  /// - a new URL is inserted, its folders and tags becoming tags;
  /// - an existing one gains the missing tags, a title or description only
  ///   if it has none, and the earlier creation date; to-read and favorite
  ///   are left as they are;
  /// - one in the trash is left untouched;
  /// - an entry whose URL is not http(s), or not a URL, is counted and
  ///   skipped.
  ///
  /// Folder and tag names that are not valid tags are dropped and listed in
  /// the summary. Throws [InvalidTag] (before writing anything) when one of
  /// [tags] is not valid.
  ImportSummary import(Iterable<ImportEntry> entries, {Iterable<String> tags = const []}) {
    final extra = normalizeTags(tags);
    final counts = <ImportOutcome, int>{};
    final invalid = <String>[];
    final dropped = <String>{};
    transaction(() {
      for (final entry in entries) {
        ImportOutcome outcome;
        try {
          outcome = _importOne(entry, extra, dropped);
        } on InvalidUrl catch (error) {
          outcome = ImportOutcome.invalid;
          if (invalid.length < ImportSummary.invalidSamples) invalid.add(error.message);
        }
        counts.update(outcome, (n) => n + 1, ifAbsent: () => 1);
      }
    });
    return ImportSummary(counts, invalidUrls: invalid, droppedTags: dropped.toList());
  }

  /// Throws [InvalidUrl] for an entry whose URL is not a URL.
  ImportOutcome _importOne(ImportEntry entry, List<String> extra, Set<String> dropped) {
    final String url;
    try {
      url = canonicalUrl(entry.url);
    } on UnsupportedScheme {
      return ImportOutcome.skippedScheme;
    }
    final tags = {
      ..._validTags([...entry.folders, ...entry.tags], dropped),
      ...extra,
    }.toList();
    final old = _store.findByUrl(url);
    if (old == null) {
      _store.insert(
        NewBookmark(
          url: url,
          title: entry.title.trim(),
          description: entry.description.trim(),
          tags: tags,
          toRead: entry.toRead,
          createdAt: entry.createdAt,
        ),
      );
      return ImportOutcome.added;
    }
    if (old.isDeleted) return ImportOutcome.skippedDeleted;
    return _merge(old, entry, tags) ? ImportOutcome.merged : ImportOutcome.unchanged;
  }

  /// Fills what [old] lacks from [entry]; whether anything changed.
  bool _merge(Bookmark old, ImportEntry entry, List<String> tags) {
    String? fill(String current, String incoming) =>
        current.isEmpty && incoming.trim().isNotEmpty ? incoming.trim() : null;
    final title = fill(old.title, entry.title);
    final description = fill(old.description, entry.description);
    final created = entry.createdAt;
    final earlier = created != null && created.isBefore(old.createdAt) ? created : null;
    final newTags = [
      for (final t in tags)
        if (!old.tags.contains(t)) t,
    ];
    if (title == null && description == null && earlier == null && newTags.isEmpty) return false;
    _store.merge(old.id, title: title, description: description, createdAt: earlier, tags: newTags);
    return true;
  }

  /// The valid tag names among [names]; invalid ones go to [dropped], empty
  /// ones (an unnamed folder) are ignored.
  static List<String> _validTags(List<String> names, Set<String> dropped) {
    final valid = <String>[];
    for (final name in names) {
      if (name.trim().isEmpty) continue;
      try {
        valid.add(normalizeTag(name));
      } on InvalidTag {
        dropped.add(name);
      }
    }
    return valid;
  }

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
