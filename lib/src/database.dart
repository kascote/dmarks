import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'database.g.dart';

/// Create a Dabase object
@DriftDatabase(include: {'tables.drift'})
class AppDatabase extends _$AppDatabase {
  /// Create a database object
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return NativeDatabase.createInBackground(File('./dmarks.db'));
  }

  /// addBookmark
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

  /// Check if a bookmark url exists
  Future<int?> bookmarkExists({required String url}) async {
    final rc = await (select(bookmarks)
          ..where((b) => b.url.equals(url))
          ..limit(1))
        .getSingleOrNull();

    return rc?.id;
  }

  /// Check if a tag exists, return null if not exits or the tag id
  Future<int?> tagExists({required String tag}) async {
    final rc = await (select(tags)
          ..where((t) => t.name.equals(tag))
          ..limit(1))
        .getSingleOrNull();

    return rc?.id;
  }

  /// Add tag
  Future<int> addTag({required String tag}) async {
    return into(tags).insert(
      TagsCompanion.insert(
        name: tag,
      ),
    );
  }

  /// Check if tag exists, create if not, return id
  Future<int> checkAddTag({required String tag}) async {
    var tagId = await tagExists(tag: tag);
    return tagId ??= await addTag(tag: tag);
  }

  /// addTags
  Future<int> addBookmarkTag({required int bookmarkId, required int tagId}) async {
    return into(bookmarkTags).insert(
      BookmarkTagsCompanion.insert(
        bookmarkId: bookmarkId,
        tagId: tagId,
      ),
    );
  }
}
