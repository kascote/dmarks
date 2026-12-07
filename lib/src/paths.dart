import 'dart:io';

/// Every file location dmarks uses, resolved from the environment in this
/// one place: the database, its backups, the server log and the launchd
/// agent. Nothing else reads `HOME` or spells out a directory.
final class DmarksPaths {
  new({String? home, String? databaseOverride}) : _home = _nonEmpty(home), _databaseEnv = _nonEmpty(databaseOverride);

  /// Reads [environment] (default: the process's).
  factory fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    return DmarksPaths(home: env['HOME'], databaseOverride: env[databaseEnvVar]);
  }

  /// Environment variable that names the database file.
  static const databaseEnvVar = 'DMARKS_DB';

  static const _dataDirName = '.dmarks';
  static const _databaseName = 'dmarks.db';
  static const _backupsName = 'backups';

  /// The default database, as help texts show it.
  static const defaultDatabaseHelp = '~/$_dataDirName/$_databaseName';

  /// Where backups go, as help texts show it.
  static const backupsHelp = '$_backupsName/ next to the database (~/$_dataDirName/$_backupsName/ by default)';

  final String? _home;
  final String? _databaseEnv;

  /// The user's home directory. Throws a [StateError] when `HOME` is not set.
  String get home => _home ?? (throw StateError('HOME is not set: pass --db or set $databaseEnvVar.'));

  /// Where dmarks keeps its own files: `~/.dmarks`.
  String get dataDir => _join([home, _dataDirName]);

  /// The database: [flag] (`--db`), else `$DMARKS_DB`, else
  /// `~/.dmarks/dmarks.db`. Always absolute, so it does not depend on the
  /// working directory.
  String database({String? flag}) {
    final chosen = _nonEmpty(flag) ?? _databaseEnv;
    return chosen != null ? File(chosen).absolute.path : _join([dataDir, _databaseName]);
  }

  /// Where `dmarks backup` writes by default: `backups/<name>-<UTC time>.db`
  /// next to [database].
  String backupFile(String database, DateTime now) => _backup(database, '', now);

  /// Where the copy taken before migrating [database] from schema [version]
  /// goes: `backups/<name>-v<version>-<UTC time>.db` next to it.
  String migrationBackupFile(String database, int version, DateTime now) => _backup(database, '-v$version', now);

  /// The server's log when launchd runs it: `~/.dmarks/dmarks.log`.
  String get serverLog => _join([dataDir, 'dmarks.log']);

  /// The plist of the launchd user agent [label]:
  /// `~/Library/LaunchAgents/<label>.plist`.
  String launchAgent(String label) => _join([home, 'Library', 'LaunchAgents', '$label.plist']);

  String _backup(String database, String infix, DateTime now) {
    final file = File(database);
    final name = file.uri.pathSegments.last;
    final stem = name.endsWith('.db') ? name.substring(0, name.length - 3) : name;
    return _join([file.parent.path, _backupsName, '$stem$infix-${timestamp(now)}.db']);
  }
}

/// `20261207T103000Z`: UTC, sortable, safe in a file name.
String timestamp(DateTime time) {
  final t = time.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
}

String _join(List<String> parts) => parts.join(Platform.pathSeparator);

String? _nonEmpty(String? value) => value == null || value.isEmpty ? null : value;
