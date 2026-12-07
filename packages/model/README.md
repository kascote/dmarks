# model

dmarks domain types, shared by the server, the CLI and the web UI:
`Bookmark`, `NewBookmark`, `BookmarkPatch`, `Tag`, `BookmarkQuery`, the
`Page` envelope, their JSON form (`toJson` / `fromJson`), the typed errors
(`DmarksException`), and the two input rules: `canonicalUrl` and
`normalizeTag`.

- Platform: pure Dart (VM and web); no `dart:io`, `sqlite3` or `package:web`.
- Tests: `dart test`
