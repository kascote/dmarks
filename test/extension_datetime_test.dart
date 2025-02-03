import 'package:test/test.dart';

import '../lib/src/extensions/datetime.dart';

void main() {
  group('DateTimeExtension', () {
    test('beginningOfDate sets time to start of day', () {
      // Arrange
      final dates = [
        DateTime(2024, 2, 2, 14, 30, 45, 500), // Regular time
        DateTime(2024, 2, 2, 0, 0, 0, 1), // Just after midnight
        DateTime(2024, 2, 2, 23, 59, 59, 999), // End of day
      ];

      for (final date in dates) {
        // Act
        final result = date.beginningOfDate();

        // Assert
        expect(result.year, equals(date.year));
        expect(result.month, equals(date.month));
        expect(result.day, equals(date.day));
        expect(result.hour, equals(0));
        expect(result.minute, equals(0));
        expect(result.second, equals(0));
        expect(result.millisecond, equals(0));
      }
    });

    test('endOfDate sets time to end of day', () {
      // Arrange
      final dates = [
        DateTime(2024, 2, 2, 14, 30, 45, 500), // Regular time
        DateTime(2024, 2, 2, 0, 0, 0, 0), // Start of day
        DateTime(2024, 2, 2, 23, 59, 59, 998), // Just before end of day
      ];

      for (final date in dates) {
        // Act
        final result = date.endOfDate();

        // Assert
        expect(result.year, equals(date.year));
        expect(result.month, equals(date.month));
        expect(result.day, equals(date.day));
        expect(result.hour, equals(23));
        expect(result.minute, equals(59));
        expect(result.second, equals(59));
        expect(result.millisecond, equals(999));
      }
    });

    test('handles edge cases', () {
      // Test leap year
      final leapYearDate = DateTime(2024, 2, 29, 12, 0);
      expect(leapYearDate.beginningOfDate().day, equals(29));
      expect(leapYearDate.endOfDate().day, equals(29));

      // Test year boundary
      final yearEnd = DateTime(2024, 12, 31, 12, 0);
      expect(yearEnd.beginningOfDate().year, equals(2024));
      expect(yearEnd.endOfDate().year, equals(2024));

      // Test month boundary
      final monthEnd = DateTime(2024, 1, 31, 12, 0);
      expect(monthEnd.beginningOfDate().month, equals(1));
      expect(monthEnd.endOfDate().month, equals(1));
    });

    test('maintains UTC status', () {
      // Arrange
      final utcDate = DateTime.utc(2024, 2, 2, 12, 0);
      final localDate = DateTime(2024, 2, 2, 12, 0);

      // Act & Assert
      expect(utcDate.beginningOfDate().isUtc, isTrue);
      expect(utcDate.endOfDate().isUtc, isTrue);
      expect(localDate.beginningOfDate().isUtc, isFalse);
      expect(localDate.endOfDate().isUtc, isFalse);
    });
  });
}
