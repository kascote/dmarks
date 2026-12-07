import 'package:args/command_runner.dart';

import 'add_command.dart';
import 'backup_command.dart';
import 'import_command.dart';
import 'list_command.dart';
import 'serve_command.dart';
import 'service_command.dart';
import 'tags_command.dart';
import 'trash_commands.dart';
import 'update_command.dart';
import 'validate_command.dart';
import 'version_command.dart';

/// The `dmarks` command line.
CommandRunner<int> buildRunner() =>
    CommandRunner<int>('dmarks', 'Personal bookmarks manager: a CLI and a web UI on localhost.')
      ..addCommand(AddCommand())
      ..addCommand(ListCommand())
      ..addCommand(ShowCommand())
      ..addCommand(UpdateCommand())
      ..addCommand(DeleteCommand())
      ..addCommand(RestoreCommand())
      ..addCommand(PurgeCommand())
      ..addCommand(TagsCommand())
      ..addCommand(ValidateCommand())
      ..addCommand(ImportCommand())
      ..addCommand(BackupCommand())
      ..addCommand(ServeCommand())
      ..addCommand(ServiceCommand())
      ..addCommand(VersionCommand());
