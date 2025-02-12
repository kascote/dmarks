import 'package:args/args.dart';
import 'package:args/command_runner.dart';

final _trueValues = ['true', 'yes', 'on', '1'];

/// ArgResults extension
extension ArgUtils on ArgResults {
  /// Get an integer value from the ArgResults
  int? getInt(String key, {int? defaultValue}) {
    if (!wasParsed(key)) return defaultValue;
    final value = this[key] as String;
    return int.tryParse(value) ?? defaultValue;
  }

  /// Get a boolean value from the ArgResults
  bool getBool(String key) {
    if (!wasParsed(key)) return false;
    final value = this[key] as String;
    return _trueValues.contains(value.toLowerCase());
  }

  /// Get a list of strings from the ArgResults
  List<String> getList(String key) {
    if (!wasParsed(key)) return [];
    final value = this[key] as String;
    return value.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  /// Get a list of integers from the ArgResults
  List<int> getListInt(String key) {
    if (!wasParsed(key)) return [];
    final value = this[key] as String;
    return value.split(',').fold(<int>[], (acc, e) {
      final id = int.tryParse(e.trim());
      if (id == null) throw UsageException('Invalid integer value [$e]', '');
      acc.add(id);
      return acc;
    });
  }

  /// Get a string value from the ArgResults
  String? getString(String key, {String? defaultValue}) {
    if (!wasParsed(key)) return defaultValue;
    return this[key] as String;
  }
}
