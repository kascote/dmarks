/// One bookmark as a browser export has it, before any rule is applied: the
/// URL is raw (possibly invalid, possibly `javascript:`), tags and folder
/// names are not normalized.
final class ImportEntry {
  const new({
    required this.url,
    this.title = '',
    this.description = '',
    this.folders = const [],
    this.tags = const [],
    this.createdAt,
    this.toRead = false,
  });

  final String url;
  final String title;
  final String description;

  /// The folders it sits in, outermost first, browser root folders left
  /// out. Each level is one name, never a joined path.
  final List<String> folders;

  /// Tags the source itself carries (Firefox and HTML `TAGS`, Pinboard).
  final List<String> tags;

  /// When it was bookmarked, to the millisecond; `null` when the source has
  /// no usable date.
  final DateTime? createdAt;
  final bool toRead;

  @override
  String toString() => 'ImportEntry($url, folders: $folders, tags: $tags)';
}

/// The browser export formats `dmarks import` reads.
enum ImportFormat {
  /// A Firefox JSON backup (Library › Import and Backup › Backup…).
  firefox,

  /// Chrome's own `Bookmarks` file, from the profile directory.
  chrome,

  /// A Netscape bookmark file: the HTML export of Firefox and Chrome.
  html,

  /// A Pinboard JSON export.
  pinboard,
}

/// A file that is not the format it was read as: nothing is imported from
/// it.
final class ImportFileError implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}

/// [ms] milliseconds since 1970 as a UTC date; `null` for a missing or
/// non-positive value.
DateTime? dateFromMs(int? ms) => ms == null || ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

/// [text] split on [separator], each piece trimmed, empty ones dropped.
List<String> splitTags(Object? text, Pattern separator) => text is String
    ? [
        for (final t in text.split(separator))
          if (t.trim().isNotEmpty) t.trim(),
      ]
    : const [];
