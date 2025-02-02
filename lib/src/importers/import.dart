/// Represents a bookmark entry with its folder path and details
typedef BookmarkEntry = ({
  String folder,
  String title,
  String description,
  String dateAdded,
  String uri,
  String toRead,
});

/// Custom exception for JSON structure validation errors
class JsonStructureException implements Exception {
  /// Exception message
  final String message;

  /// Create a new exception with a custom message
  JsonStructureException(this.message);

  @override
  String toString() => 'JsonStructureException: $message';
}
