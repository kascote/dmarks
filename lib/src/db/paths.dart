import 'dart:io';

/// Environment variable that names the database file.
const dbEnvVar = 'DMARKS_DB';

/// Where the database lives: [flag] (`--db`), else `$DMARKS_DB`, else
/// `~/.dmarks/dmarks.db`. Always an absolute path, so it does not depend on
/// the working directory.
///
/// Throws a [StateError] when the default is needed and `HOME` is not set.
String resolveDbPath({String? flag, Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final chosen = _nonEmpty(flag) ?? _nonEmpty(env[dbEnvVar]);
  if (chosen != null) return File(chosen).absolute.path;
  final home = _nonEmpty(env['HOME']);
  if (home == null) {
    throw StateError('HOME is not set: pass --db or set $dbEnvVar.');
  }
  return [home, '.dmarks', 'dmarks.db'].join(Platform.pathSeparator);
}

String? _nonEmpty(String? value) => value == null || value.isEmpty ? null : value;
