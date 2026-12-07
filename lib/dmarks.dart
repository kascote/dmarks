/// The dmarks CLI and server.
library;

import 'dart:io';

import 'package:args/command_runner.dart';

import 'src/cli/runner.dart';

export 'src/version.dart' show version;

/// Runs the `dmarks` command line with [args] and returns the exit code.
Future<int> runCli(List<String> args) async {
  try {
    return await buildRunner().run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    return 64;
  }
}
