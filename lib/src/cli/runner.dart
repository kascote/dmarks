import 'package:args/command_runner.dart';

import 'serve_command.dart';
import 'version_command.dart';

/// The `dmarks` command line.
CommandRunner<int> buildRunner() =>
    CommandRunner<int>('dmarks', 'Personal bookmarks manager: a CLI and a web UI on localhost.')
      ..addCommand(ServeCommand())
      ..addCommand(VersionCommand());
