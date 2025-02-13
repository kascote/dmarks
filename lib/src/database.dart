import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import './config.dart';
import './extensions/datetime.dart';

part 'database.g.dart';

/// Create a Database object
@DriftDatabase(include: {'tables.drift'})
class AppDatabase extends _$AppDatabase {
  /// Create a database object
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (m) async {
        await m.createAll();
      },
      onUpgrade: (m, from, to) async {
        // This is similar to the `onUpgrade` callback from sqflite. When
        // migrating to drift, it should contain your existing migration logic.
        // You can access the raw database by using `customStatement`
      },
      beforeOpen: (details) async {
        await customStatement('pragma foreign_keys = ON;');
        await customStatement('pragma encoding = "UTF-8";');
      },
    );
  }

  static QueryExecutor _openConnection() {
    return NativeDatabase.createInBackground(File(Config().databasePath), logStatements: true);
  }

  /// Adds a bookmark to the database.
  ///
  /// The [url] and [title] parameters are required. Optional parameters are [description],
  /// [tags], [dateAdded], and [toRead].
  ///
  /// Returns the ID of the newly added bookmark.
  Future<int> addBookmark({
    required String url,
    required String title,
    String? description,
    List<String>? tags,
    DateTime? dateAdded,
    bool toRead = false,
  }) async {
    var bookmarkId = 0;
    await transaction(
      () async {
        bookmarkId = await into(bookmarks).insert(
          BookmarksCompanion.insert(
            url: url,
            title: title,
            description: Value(description),
            createdAt: Value(dateAdded?.toIso8601String() ?? DateTime.now().toIso8601String()),
            toRead: Value(toRead),
          ),
        );

        if (tags != null) {
          for (final tag in tags) {
            if (tag.trim().isEmpty) continue;

            final tagId = await checkAddTag(tag: tag);
            await addBookmarkTag(bookmarkId: bookmarkId, tagId: tagId);
          }
        }
      },
    );
    return bookmarkId;
  }

  /// Retrieves a list of bookmarks from the database.
  ///
  /// The [limit] parameter specifies the maximum number of bookmarks to return.
  /// By default, it is set to 10. The [isValid] parameter specifies whether to filter
  /// bookmarks based on their validity.
  ///
  /// Returns a [Future] that completes with a list of [Bookmark] objects.
  Future<List<Bookmark>> getBookmarks({int limit = -1, bool isValid = true, bool isDeleted = false}) async {
    final query = select(bookmarks);
    if (limit > 0) query.limit(limit);

    if (isDeleted) {
      query.where((tbl) => tbl.deletedAt.isNotNull());
    } else {
      query.where((tbl) => tbl.isValid.equals(isValid) & tbl.deletedAt.isNull());
    }
    return query.get();
  }

  /// Retrieves a list of bookmarks by tag ID.
  ///
  /// The [tagId] parameter specifies the ID of the tag.
  ///
  /// Returns a [Future] that completes with a list of [Bookmark] objects.
  Future<List<Bookmark>> getBookmarksByTag(int tagId) async {
    final query = select(bookmarks).join([
      innerJoin(bookmarkTags, bookmarkTags.bookmarkId.equalsExp(bookmarks.id)),
    ])
      ..where(bookmarkTags.tagId.equals(tagId));

    final results = await query.get();
    return results.map((row) => row.readTable(bookmarks)).toList();
  }

  /// Retrieves a list of bookmarks by multiple tags.
  ///
  /// The [tags] parameter specifies a list of tag names.
  ///
  /// Returns a [Future] that completes with a list of [Bookmark] objects.
  Future<List<Bookmark>> getBookmarksByTags(List<String> tagList) async {
    final query = select(bookmarks).join([
      innerJoin(bookmarkTags, bookmarkTags.bookmarkId.equalsExp(bookmarks.id)),
      innerJoin(tags, tags.id.equalsExp(bookmarkTags.tagId)),
    ])
      ..where(tags.name.isIn(tagList));

    final results = await query.get();
    return results.map((row) => row.readTable(bookmarks)).toList();
  }

  /// Checks if a bookmark with the given [url] exists.
  ///
  /// Returns the ID of the bookmark if it exists, otherwise null.
  Future<int?> bookmarkExists({required String url}) async {
    final rc = await (select(bookmarks)
          ..where((b) => b.url.equals(url))
          ..limit(1))
        .getSingleOrNull();

    return rc?.id;
  }

  /// Checks if a tag with the given [tag] exists.
  ///
  /// Returns the ID of the tag if it exists, otherwise null.
  Future<int?> tagExists({required String tag}) async {
    final rc = await (select(tags)
          ..where((t) => t.name.equals(tag))
          ..limit(1))
        .getSingleOrNull();

    return rc?.id;
  }

  /// Retrieves a list of tags from the database.
  /// Optional parameters [tagList] specifies a list of tags to retrieve and
  /// [countFilter] specifies a filter for the number of bookmarks tagged.
  Future<List<(Tag, int)>> getTags({required List<String> tagList, String? countFilter}) async {
    final query = select(tags).join([
      leftOuterJoin(bookmarkTags, bookmarkTags.tagId.equalsExp(tags.id)),
    ]);

    if (tagList.isNotEmpty) {
      query.where(tags.name.isIn(tagList));
    }

    final totBookmarksCol = bookmarkTags.bookmarkId.count();
    final results = await (query
          ..groupBy([tags.id])
          ..addColumns([totBookmarksCol])
          ..orderBy([OrderingTerm(expression: tags.name)]))
        .get();

    final operator = countFilter != null ? countFilter[0] : null;
    final count = countFilter != null ? int.tryParse(countFilter.substring(1)) : null;

    return results.fold<List<(Tag, int)>>([], (acc, row) {
      final tag = row.readTable(tags);
      final tagCount = row.read(totBookmarksCol) ?? 0;

      if (countFilter == null ||
          (operator == '>' && tagCount > count!) ||
          (operator == '<' && tagCount < count!) ||
          (operator == '=' && tagCount == count!)) {
        acc.add((tag, tagCount));
      }

      return acc;
    });
  }

  /// Adds a new tag to the database.
  ///
  /// The [tag] parameter is required.
  ///
  /// Returns the ID of the newly added tag.
  Future<int> addTag({required String tag}) async {
    return into(tags).insert(
      TagsCompanion.insert(
        name: tag,
      ),
    );
  }

  /// Checks if a tag with the given [tag] exists, and creates it if it does not.
  ///
  /// Returns the ID of the tag.
  Future<int> checkAddTag({required String tag}) async {
    var tagId = await tagExists(tag: tag);
    return tagId ??= await addTag(tag: tag);
  }

  /// Adds a tag to a bookmark.
  ///
  /// The [bookmarkId] and [tagId] parameters are required.
  ///
  /// Returns the ID of the newly added bookmark-tag relation.
  Future<int> addBookmarkTag({required int bookmarkId, required int tagId}) async {
    return into(bookmarkTags).insert(
      BookmarkTagsCompanion.insert(
        bookmarkId: bookmarkId,
        tagId: tagId,
      ),
    );
  }

  /// Removes a tag from a bookmark.
  ///
  /// The [bookmarkId] and [tagId] parameters are required.
  ///
  /// Returns the number of rows affected.
  Future<int> removeBookmarkTag({required int bookmarkId, required int tagId}) async {
    return (delete(bookmarkTags)
          ..where(
            (tbl) => tbl.bookmarkId.equals(bookmarkId) & tbl.tagId.equals(tagId),
          ))
        .go();
  }

  /// Removes a tag from all bookmarks.
  ///
  /// The [tagId] parameter is required.
  ///
  /// Returns the number of rows affected.
  Future<int> removeTagFromAllBookmarks({required int tagId}) async {
    return (delete(bookmarkTags)
          ..where(
            (tbl) => tbl.tagId.equals(tagId),
          ))
        .go();
  }

  /// Updates an existing bookmark.
  ///
  /// The [bookmark] parameter is required.
  Future<void> updateBookmark({required Bookmark bookmark}) async {
    await update(bookmarks).replace(bookmark);
  }

  /// Soft deletes a bookmark by ID.
  ///
  /// The [bookmarkId] parameter is required. The [forceDelete] parameter specifies whether to
  /// permanently delete the bookmark if it is already soft deleted.
  ///
  /// Returns the number of rows affected.
  Future<int> softDeleteBookmark({required int bookmarkId, bool forceDelete = false}) async {
    if (forceDelete) {
      return (delete(bookmarks)..where((tbl) => tbl.id.equals(bookmarkId))).go();
    } else {
      return (update(bookmarks)..where((tbl) => tbl.id.equals(bookmarkId))).write(
        BookmarksCompanion(
          deletedAt: Value(DateTime.now().toIso8601String()),
        ),
      );
    }
  }

  /// Restore a bookmark by ID.
  ///
  /// The [bookmarkId] parameter is required.
  ///
  /// Returns the number of rows affected.
  Future<int> restoreBookmark({required int bookmarkId}) async {
    return (update(bookmarks)..where((tbl) => tbl.id.equals(bookmarkId))).write(
      const BookmarksCompanion(
        deletedAt: Value(null),
      ),
    );
  }

  /// Streams bookmarks in batches.
  ///
  /// The [batch] parameter specifies the number of bookmarks per batch. Optional parameters
  /// are [batchLimit] and [tagList] for filtering.
  ///
  /// Returns a stream of bookmark batches.
  Stream<Iterable<Bookmark>> getBookmarksInBatch({
    required int batch,
    int? batchLimit,
    List<String>? tagList,
    DateTime? lastCheckedSince,
    bool onlyInvalids = false,
  }) async* {
    var batchRemaining = batchLimit ?? -1;
    if (batchRemaining == 0) return;

    var lastId = -1;
    final tagFilter = tagList != null && tagList.isNotEmpty ? _createTagFilter(tagList) : null;

    do {
      final bookmarksInBatch = await _fetchBookmarksBatch(lastId, batch, tagFilter, lastCheckedSince, onlyInvalids);
      if (bookmarksInBatch.isEmpty) break;

      lastId = bookmarksInBatch.last.id;
      yield bookmarksInBatch;

      if (batchRemaining != -1) {
        batchRemaining -= 1;
      }
    } while (batchRemaining == -1 || batchRemaining > 0);
  }

  /// Creates a tag filter subquery.
  ///
  /// The [tagList] parameter specifies a list of tags to filter the bookmarks.
  ///
  /// Returns a subquery for filtering bookmarks by tags.
  Subquery<TypedResult> _createTagFilter(List<String> tagList) {
    return Subquery(
      select(bookmarkTags, distinct: true).join([
        leftOuterJoin(tags, tags.id.equalsExp(bookmarkTags.tagId)),
      ])
        ..where(tags.name.isIn(tagList)),
      'bookmarkId',
    );
  }

  /// Fetches a batch of bookmarks.
  ///
  /// The [lastId] parameter specifies the ID of the last bookmark in the previous batch.
  /// The [batch] parameter specifies the number of bookmarks per batch. The [tagFilter]
  /// parameter specifies a subquery for filtering bookmarks by tags.
  ///
  /// Returns a list of bookmarks in the batch.
  Future<List<Bookmark>> _fetchBookmarksBatch(
    int lastId,
    int batch,
    Subquery<TypedResult>? tagFilter,
    DateTime? lastCheckedSince,
    bool onlyInvalids,
  ) async {
    final query = select(bookmarks).join([
      if (tagFilter != null)
        innerJoin(
          tagFilter,
          tagFilter.ref(bookmarkTags.bookmarkId).equalsExp(bookmarks.id),
          useColumns: false,
        ),
    ])
      ..where(
        bookmarks.id.isBiggerThanValue(lastId) &
            bookmarks.isValid.isValue(!onlyInvalids) &
            (bookmarks.lastChecked.isNull() |
                bookmarks.lastChecked.isSmallerThanValue(
                  lastCheckedSince?.toIso8601String() ?? DateTime.now().beginningOfDate().toIso8601String(),
                )),
      )
      ..orderBy([
        OrderingTerm(expression: bookmarks.id),
      ])
      ..limit(batch);

    final results = await query.get();
    return results.map((row) => row.readTable(bookmarks)).toList();
  }

  /// Retrieves bookmarks by a list of IDs.
  ///
  /// The [ids] parameter specifies the list of bookmark IDs.
  ///
  /// Returns a [Future] that completes with a list of [Bookmark] objects if found, otherwise an empty list.
  Future<List<Bookmark>> getBookmarksByIds(List<int> ids) async {
    if (ids.isEmpty) return [];
    final query = select(bookmarks)..where((tbl) => tbl.id.isIn(ids) & tbl.deletedAt.isNull());
    return query.get();
  }

  /// Retrieves a bookmark by ID.
  ///
  /// The [id] parameter specifies the ID of the bookmark.
  ///
  /// Returns a [Future] that completes with the [Bookmark] object if found, otherwise null.
  Future<Bookmark?> getBookmarkById(int id) async {
    return (select(bookmarks)..where((tbl) => tbl.id.equals(id) & tbl.deletedAt.isNull())).getSingleOrNull();
  }

  /// Updates the URL of an existing bookmark.
  ///
  /// The [id] and [url] parameters are required.
  Future<void> updateBookmarkUrl({required int id, required String url}) async {
    await (update(bookmarks)..where((tbl) => tbl.id.equals(id))).write(
      BookmarksCompanion(
        url: Value(url),
        isValid: const Value(true),
        lastChecked: const Value(null),
      ),
    );
  }
}
