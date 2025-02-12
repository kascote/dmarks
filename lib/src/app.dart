import 'dart:io' as io;

import 'package:args/command_runner.dart';

import 'commands/add.dart';
import 'commands/delete.dart';
import 'commands/import.dart';
import 'commands/list.dart';
import 'commands/tags.dart';
import 'commands/update.dart';
import 'commands/validate.dart';
import 'config.dart';
import 'shared/exit_code.dart';

const String _appName = 'dmarks';
const String _appDescription = '$_appName is a tool for managing bookmarks';

/// AppInfo holds application information
typedef AppInfo = ({String appName, String appDescription});

/// Context object
class Context {
  /// App info record
  late final AppInfo appInfo;

  /// Application settings
  late final Config config;

  /// Creates a new Context
  Context({required this.appInfo, required this.config});
}

/// Application
class App {
  late final Context _ctx;
  late final CommandRunner<int> _runner;

  /// Creates a new App
  App() {
    _ctx = Context(
      appInfo: (appName: _appName, appDescription: _appDescription),
      config: Config(),
    );

    _runner = CommandRunner<int>(_appName, _appDescription)
      ..addCommand(AddCommand(_ctx))
      ..addCommand(ImportCommand(_ctx))
      ..addCommand(ListCommand(_ctx))
      ..addCommand(ValidateCommand(_ctx))
      ..addCommand(TagsCommand(_ctx))
      ..addCommand(DeleteCommand(_ctx))
      ..addCommand(UpdateCommand(_ctx));
  }

  /// Run the application
  Future<int> run(List<String> args) async {
    var exitCode = 0;
    try {
      exitCode = await _runner.run(args) ?? ExitCode.general.value;
    } on UsageException catch (e) {
      io.stderr.writeln(e.toString());
      exitCode = ExitCode.usage.value;
    } catch (e, st) {
      io.stderr.writeln('Unexpected error: $e\n$st');
      exitCode = ExitCode.error.value;
    }

    return exitCode;
  }
}
