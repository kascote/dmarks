/// Extension on [DateTime] to provide helper methods for date manipulation
extension DateTimeExtension on DateTime {
  /// Returns a new [DateTime] instance set to the beginning (00:00:00.000)
  /// of the current date
  ///
  /// Example:
  /// ```dart
  /// final date = DateTime(2024, 2, 2, 14, 30, 45);
  /// final beginning = date.beginningOfDate(); // 2024-02-02 00:00:00.000
  /// ```
  DateTime beginningOfDate() {
    if (isUtc) return DateTime.utc(year, month, day);
    return DateTime(year, month, day);
  }

  /// Returns a new [DateTime] instance set to the end (23:59:59.999)
  /// of the current date
  ///
  /// Example:
  /// ```dart
  /// final date = DateTime(2024, 2, 2, 14, 30, 45);
  /// final end = date.endOfDate(); // 2024-02-02 23:59:59.999
  /// ```
  DateTime endOfDate() {
    if (isUtc) return DateTime.utc(year, month, day, 23, 59, 59, 999);
    return DateTime(year, month, day, 23, 59, 59, 999);
  }
}
