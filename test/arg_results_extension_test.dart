import 'package:args/args.dart';
import 'package:dmarks/src/extensions/arg_results.dart';
import 'package:test/test.dart';

void main() {
  group('ArgUtils Extension', () {
    late ArgResults argResults;

    setUp(() {
      final parser = ArgParser()
        ..addOption('intKey')
        ..addOption('boolKey')
        ..addOption('listKey')
        ..addOption('listIntKey')
        ..addOption('stringKey');
      argResults = parser.parse(
        [
          '--intKey',
          '42',
          '--boolKey',
          'true',
          '--listKey',
          'a,b,c',
          '--listIntKey',
          '1,2,3',
          '--stringKey',
          'hello',
        ],
      );
    });

    test('getInt returns correct integer value', () {
      expect(argResults.getInt('intKey'), 42);
    });

    test('getInt returns default value if key not parsed', () {
      final parser = ArgParser()..addOption('intKey');
      argResults = parser.parse([]);
      expect(argResults.getInt('intKey', defaultValue: 10), 10);
    });

    test('getInt returns null if key not parsed and no default value', () {
      final parser = ArgParser()..addOption('intKey');
      argResults = parser.parse([]);
      expect(argResults.getInt('intKey'), isNull);
    });

    test('getBool returns correct boolean value', () {
      expect(argResults.getBool('boolKey'), isTrue);
    });

    test('getBool returns false if key not parsed', () {
      final parser = ArgParser()..addOption('boolKey');
      argResults = parser.parse([]);
      expect(argResults.getBool('boolKey'), isFalse);
    });

    test('getList returns correct list of strings', () {
      expect(argResults.getList('listKey'), ['a', 'b', 'c']);
    });

    test('getList returns empty list if key not parsed', () {
      final parser = ArgParser()..addOption('listKey');
      argResults = parser.parse([]);
      expect(argResults.getList('listKey'), isEmpty);
    });

    test('getList handles empty values correctly', () {
      final parser = ArgParser()..addOption('listKey');
      argResults = parser.parse(['--listKey', 'a,,c,d']);
      expect(argResults.getList('listKey'), ['a', 'c', 'd']);
    });

    test('getListInt returns correct list of integers', () {
      expect(argResults.getListInt('listIntKey'), [1, 2, 3]);
    });

    test('getListInt returns empty list if key not parsed', () {
      final parser = ArgParser()..addOption('listIntKey');
      argResults = parser.parse([]);
      expect(argResults.getListInt('listIntKey'), isEmpty);
    });

    test('getListInt handles empty values correctly', () {
      final parser = ArgParser()..addOption('listIntKey');
      argResults = parser.parse(['--listIntKey', '1,,3,4']);
      expect(() => argResults.getListInt('listIntKey'), throwsException);
    });

    test('getString returns correct string value', () {
      expect(argResults.getString('stringKey'), 'hello');
    });

    test('getString returns default value if key not parsed', () {
      final parser = ArgParser()..addOption('stringKey');
      argResults = parser.parse([]);
      expect(argResults.getString('stringKey', defaultValue: 'default'), 'default');
    });

    test('getString returns null if key not parsed and no default value', () {
      final parser = ArgParser()..addOption('stringKey');
      argResults = parser.parse([]);
      expect(argResults.getString('stringKey'), isNull);
    });

    test('getBool handles various true values', () {
      final parser = ArgParser()..addOption('boolKey');
      argResults = parser.parse(['--boolKey', 'yes']);
      expect(argResults.getBool('boolKey'), isTrue);

      argResults = parser.parse(['--boolKey', 'on']);
      expect(argResults.getBool('boolKey'), isTrue);

      argResults = parser.parse(['--boolKey', '1']);
      expect(argResults.getBool('boolKey'), isTrue);
    });

    test('getBool handles various false values', () {
      final parser = ArgParser()..addOption('boolKey');
      argResults = parser.parse(['--boolKey', 'no']);
      expect(argResults.getBool('boolKey'), isFalse);

      argResults = parser.parse(['--boolKey', 'off']);
      expect(argResults.getBool('boolKey'), isFalse);

      argResults = parser.parse(['--boolKey', '0']);
      expect(argResults.getBool('boolKey'), isFalse);
    });
  });
}
