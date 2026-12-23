import 'package:model/model.dart';

import '../db/store.dart';
import '../import/entry.dart';
import '../import/summary.dart';
import 'check.dart';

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

  /// Renames a tag; renaming onto an existing tag merges the two. Returns
  /// whether it merged into an existing tag.
  bool renameTag(String from, String to) => _store.renameTag(normalizeTag(from), normalizeTag(to));

  void deleteTag(String name) => _store.deleteTag(normalizeTag(name));

  List<Tag> tags() => _store.tags();

  /// How many bookmarks the to-read, favorites, invalid and trash views
  /// have, and how many are active.
  Stats stats() => _store.stats();

  /// Records [check] on a bookmark: the failure count and validity per
  /// [LinkCheck.failuresAfter] and [LinkCheck.invalidAfter]. An ok check
  /// also sets the redirect suggestion (the check's, or none) and fills an
  /// empty title or description from the page (never overwrites them).
  ///
  /// The check's [LinkCheck.upgrade] is not applied here (see [moveUrl]).
  /// Throws [BookmarkNotFound].
  Bookmark recordCheck(BookmarkId id, LinkCheck check) => transaction(() {
    final old = _store.get(id);
    final ok = check.outcome == CheckOutcome.ok;
    _store.recordCheck(
      id,
      failures: check.failuresAfter(old.checkFailures),
      status: check.status,
      error: check.error,
      invalid: check.invalidAfter(old.checkFailures),
      redirect: ok ? check.redirect : old.redirectUrl,
    );
    final title = _fill(old.title, check.title);
    final description = _fill(old.description, check.description);
    if (title != null || description != null) _store.merge(id, title: title, description: description);
    return _store.get(id);
  });

  /// Moves a bookmark to [url], where its URL redirects. When another
  /// bookmark already has [url], that one survives: it gains the moved one's
  /// tags and the earlier creation date, and the moved one goes to the trash
  /// (so imports that still have the old URL leave it alone). Returns the
  /// bookmark that has [url] now.
  ///
  /// Throws [BookmarkNotFound], the URL errors of [add], or
  /// [BookmarkExists] (deleted) when the bookmark that has [url] is in the
  /// trash: that URL was refused.
  Bookmark moveUrl(BookmarkId id, String url) => transaction(() {
    final target = canonicalUrl(url);
    final source = _store.get(id);
    if (source.url == target) return source;
    final other = _store.findByUrl(target);
    if (other == null) return _store.update(id, BookmarkPatch(url: target));
    if (other.isDeleted) throw BookmarkExists(other.id, target, deleted: true);
    _mergeInto(other, source);
    _store.setDeleted(id, deleted: true);
    return _store.get(other.id);
  });

  /// Gives [target] the tags of [source] it lacks, and its creation date
  /// when earlier.
  void _mergeInto(Bookmark target, Bookmark source) {
    final tags = [
      for (final t in source.tags)
        if (!target.tags.contains(t)) t,
    ];
    final earlier = source.createdAt.isBefore(target.createdAt) ? source.createdAt : null;
    if (tags.isNotEmpty || earlier != null) _store.merge(target.id, createdAt: earlier, tags: tags);
  }

  /// [incoming] when [current] is empty and it is not, else `null`.
  static String? _fill(String current, String incoming) => current.isEmpty && incoming.isNotEmpty ? incoming : null;

  /// Active bookmarks to check, never checked first, then the longest
  /// unchecked: those with any of [tags] when given, only invalid ones when
  /// [invalidOnly], only those not checked since [checkedBefore] when given,
  /// at most [limit]. Throws [InvalidTag].
  List<Bookmark> toCheck({
    Iterable<String> tags = const [],
    bool invalidOnly = false,
    DateTime? checkedBefore,
    int? limit,
  }) => _store.toCheck(
    BookmarkQuery(tags: normalizeTags(tags), invalid: invalidOnly ? true : null),
    checkedBefore: checkedBefore,
    limit: limit,
  );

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
  /// [InvalidTag] for a tag filter that is not a valid name, and the URL
  /// errors of [add] for a URL filter.
  Page<Bookmark> query(BookmarkQuery query) {
    if (query.limit < 1 || query.limit > BookmarkQuery.maxLimit) {
      throw const InvalidQuery('limit must be from 1 to ${BookmarkQuery.maxLimit}');
    }
    if (query.offset < 0) throw const InvalidQuery('offset must not be negative');
    return _store.query(_normalized(query));
  }

  /// Applies [edit] to each of its bookmarks, all or none: tags added and
  /// removed, favorite and to read set, then into or out of the trash.
  /// Returns the bookmarks it applied to. Throws [BookmarkNotFound] for an
  /// id with none, and as [query] does for a bad query or tag.
  List<BookmarkId> bulk(BulkEdit edit) {
    final change = edit.change;
    final add = normalizeTags(change.addTags);
    final remove = normalizeTags(change.removeTags);
    return _store.transaction(() {
      final ids = edit.ids ?? _store.ids(_normalized(edit.query!));
      for (final id in ids) {
        _bulkOne(id, change, add: add, remove: remove);
      }
      return ids;
    });
  }

  void _bulkOne(BookmarkId id, BulkChange change, {required List<String> add, required List<String> remove}) {
    _store.get(id);
    if (add.isNotEmpty) _store.addTags(id, add);
    if (remove.isNotEmpty) _store.removeTags(id, remove);
    if (change.favorite != null || change.toRead != null) {
      _store.update(id, BookmarkPatch(favorite: change.favorite, toRead: change.toRead));
    }
    if (change.trash case final trash?) _store.setDeleted(id, deleted: trash);
  }

  /// The tags on the bookmarks [query] matches (all of them: its limit,
  /// offset and sort do not count), each with how many of those bookmarks
  /// have it, most first. Throws as [query] does for a bad filter.
  List<Tag> tagsOf(BookmarkQuery query) => _store.tagsOf(_normalized(query));

  BookmarkQuery _normalized(BookmarkQuery query) => BookmarkQuery(
    text: query.text,
    url: query.url == null ? null : canonicalUrl(query.url!),
    tags: normalizeTags(query.tags),
    tagMatch: query.tagMatch,
    state: query.state,
    invalid: query.invalid,
    toRead: query.toRead,
    favorite: query.favorite,
    sort: query.sort,
    limit: query.limit,
    offset: query.offset,
  );
}
