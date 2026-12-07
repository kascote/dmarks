import 'dart:io';

import 'package:args/command_runner.dart';

import '../db/database.dart';
import '../version.dart';

class VersionCommand extends Command<int> {
  @override
  String get name => 'version';

  @override
  String get description => 'Print the dmarks and SQLite versions.';

  @override
  int run() {
    stdout
      ..writeln('dmarks $version')
      ..writeln('SQLite $sqliteVersion');
    return 0;
  }
}
