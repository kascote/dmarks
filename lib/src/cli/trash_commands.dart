import 'dart:io';

import 'package:model/model.dart';

import '../core/bookmarks.dart';
import 'db_command.dart';
import 'format.dart';

/// A command that does one thing to each bookmark id it is given. An id
/// that fails is reported and the others still go ahead; the exit code is
/// then 1.
abstract class _EachIdCommand extends DbCommand {
  /// What the output says was done: `Deleted`.
  String get done;

  /// Does it; returns the bookmark (as it was, when it is gone).
  Bookmark apply(Bookmarks marks, BookmarkId id);

  @override
  String get invocation => 'dmarks $name <id>... [options]';

  @override
  Future<int> run() async {
    final ids = idArgs();
    var failed = false;
    await withBookmarks((marks) {
      final width = ids.fold(0, (w, id) => '${id.value}'.length > w ? '${id.value}'.length : w);
      for (final id in ids) {
        try {
          final b = apply(marks, id);
          stdout.writeln('$done ${bookmarkLine(b, idWidth: width)}');
        } on DmarksException catch (e) {
          stderr.writeln('${e.message}.');
          failed = true;
        }
      }
    });
    return failed ? 1 : 0;
  }
}

class DeleteCommand extends _EachIdCommand {
  @override
  String get name => 'delete';

  @override
  String get description =>
      'Move bookmarks to the trash.\n\n'
      'A bookmark in the trash is how a URL is refused: imports leave it there. `dmarks restore` brings it back.';

  @override
  String get done => 'Deleted';

  @override
  Bookmark apply(Bookmarks marks, BookmarkId id) => marks.delete(id);
}

class RestoreCommand extends _EachIdCommand {
  @override
  String get name => 'restore';

  @override
  String get description => 'Bring bookmarks back from the trash.';

  @override
  String get done => 'Restored';

  @override
  Bookmark apply(Bookmarks marks, BookmarkId id) => marks.restore(id);
}

class PurgeCommand extends _EachIdCommand {
  @override
  String get name => 'purge';

  @override
  String get description =>
      'Forget bookmarks for good, in the trash or not.\n\n'
      'Nothing is left to refuse the URL: a later import of a browser that still has it brings it back as new. '
      'To keep a URL out, delete it instead.';

  @override
  String get done => 'Purged';

  @override
  Bookmark apply(Bookmarks marks, BookmarkId id) => marks.transaction(() {
    final b = marks.get(id);
    marks.purge(id);
    return b;
  });
}
