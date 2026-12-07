/// What an import did with one entry.
enum ImportOutcome {
  /// A new bookmark.
  added,

  /// An existing bookmark that gained a tag, a title, a description or an
  /// earlier creation date.
  merged,

  /// An existing bookmark the entry had nothing new for.
  unchanged,

  /// A URL in the trash: deleting it is how it was refused, so it is left
  /// alone.
  skippedDeleted,

  /// A URL that is not `http` or `https` (`javascript:`, `place:`, `file:`).
  skippedScheme,

  /// Text that is not a URL.
  invalid,
}

/// What an import did, entry by entry.
final class ImportSummary {
  new(Map<ImportOutcome, int> counts, {this.invalidUrls = const [], this.droppedTags = const []})
    : _counts = Map.unmodifiable(counts);

  /// How many invalid URLs [invalidUrls] lists at most.
  static const invalidSamples = 5;

  final Map<ImportOutcome, int> _counts;

  /// The first [invalidSamples] invalid entries, each a message naming the
  /// URL and what is wrong with it.
  final List<String> invalidUrls;

  /// Folder or tag names that are not valid tags (a comma in a folder's
  /// name), each once. Their bookmarks were imported without them.
  final List<String> droppedTags;

  int operator [](ImportOutcome outcome) => _counts[outcome] ?? 0;

  /// Every entry the file had.
  int get total => _counts.values.fold(0, (a, b) => a + b);
}
