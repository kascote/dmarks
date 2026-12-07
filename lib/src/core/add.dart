import 'package:model/model.dart';

import '../fetch/fetch.dart';
import 'bookmarks.dart';
import 'check.dart';

/// What adding a URL did: a new bookmark, with the `check` of its page when
/// it was fetched, or the bookmark that already had the URL (`existed`).
typedef AddResult = ({Bookmark bookmark, bool existed, LinkCheck? check});

/// Adds [draft], first fetching its page with [fetch] unless that is
/// `null`. A URL that is already bookmarked (in the trash too) is not an
/// error: the result is that bookmark, and nothing is fetched or written.
///
/// The fetch counts as the bookmark's first check: an empty title or
/// description is taken from the page, an `http` → `https` upgrade is
/// applied before adding, a permanent redirect is kept as a suggestion, and
/// a dead page is still added, marked invalid. Throws the errors of
/// [Bookmarks.add].
Future<AddResult> addBookmark(Bookmarks marks, NewBookmark draft, {Fetch? fetch}) async {
  final url = canonicalUrl(draft.url);
  final existing = marks.findByUrl(url);
  if (existing != null) return (bookmark: existing, existed: true, check: null);
  if (fetch == null) return (bookmark: marks.add(draft), existed: false, check: null);

  final check = LinkCheck.of(url, await fetch(url));
  final upgraded = check.upgrade == null ? null : marks.findByUrl(check.upgrade!);
  if (upgraded != null) return (bookmark: upgraded, existed: true, check: check);
  final bookmark = marks.transaction(() {
    final added = marks.add(
      NewBookmark(
        url: check.upgrade ?? url,
        title: draft.title.trim().isEmpty ? check.title : draft.title,
        description: draft.description.trim().isEmpty ? check.description : draft.description,
        tags: draft.tags,
        toRead: draft.toRead,
        favorite: draft.favorite,
        createdAt: draft.createdAt,
      ),
    );
    return marks.recordCheck(added.id, check);
  });
  return (bookmark: bookmark, existed: false, check: check);
}
