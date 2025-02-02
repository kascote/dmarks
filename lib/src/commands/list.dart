import 'package:args/command_runner.dart';

import '../app.dart';

/// List Bookmarks
class ListCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ListCommand
  ListCommand(this._ctx);

  @override
  String get description => 'List bookmarks';

  @override
  String get name => 'list';
}
