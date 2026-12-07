import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../paths.dart';
import '../service/launchd.dart';
import 'db_command.dart';

class ServiceCommand extends Command<int> {
  new() {
    addSubcommand(_Install());
    addSubcommand(_Uninstall());
    addSubcommand(_Status());
  }

  @override
  String get name => 'service';

  @override
  String get description =>
      'Run `dmarks serve` at login, kept running by launchd (macOS).\n\n'
      'The agent runs the binary through the path it was installed from, so point that symlink at a newer '
      'bundle and run `service install` again to upgrade.';
}

class _Install extends DbCommand {
  new() {
    argParser.addOption('port', abbr: 'p', defaultsTo: '8080', help: 'Port the server listens on.');
  }

  @override
  String get name => 'install';

  @override
  String get description =>
      'Install and start the agent; if it is running, restart it (how an upgrade is picked up). The port and the '
      'database (as resolved now, \$${DmarksPaths.databaseEnvVar} included) are written into it.';

  @override
  Future<int> run() async {
    final port = intOption('port', min: 1, max: 65535)!;
    final executable = stableExecutable(
      executable: Platform.executable,
      resolved: Platform.resolvedExecutable,
      path: Platform.environment['PATH'],
    );
    if (executable == null) {
      stderr.writeln('Cannot tell where the dmarks binary is: run `service install` from the installed dmarks.');
      return 1;
    }
    final db = dbPath;
    openDb().close(); // Fails now, not in a restart loop, if the database cannot be used.
    final agent = await _agent(paths);
    try {
      await agent.install([executable, 'serve', '--port', '$port', '--db', db]);
    } on LaunchctlError catch (e) {
      stderr.writeln('${e.message}.');
      return 1;
    }
    stdout
      ..writeln('Installed ${agent.plistPath}')
      ..writeln('Runs $executable serve --port $port --db $db')
      ..writeln('Log  ${agent.logPath}');
    final answer = await _answer(port, wait: const Duration(seconds: 3));
    stdout.writeln(answer ?? 'Not answering on http://localhost:$port/ yet: see the log.');
    return answer == null ? 1 : 0;
  }
}

class _Uninstall extends Command<int> {
  @override
  String get name => 'uninstall';

  @override
  String get description => 'Stop the agent and remove it; the server no longer starts at login.';

  @override
  Future<int> run() async {
    final agent = await _agent();
    try {
      final removed = await agent.uninstall();
      stdout.writeln(removed ? 'Removed ${agent.plistPath}' : 'Not installed.');
    } on LaunchctlError catch (e) {
      stderr.writeln('${e.message}.');
      return 1;
    }
    return 0;
  }
}

class _Status extends Command<int> {
  @override
  String get name => 'status';

  @override
  String get description => 'Whether the agent is installed, running and answering. Exit code 0 only if it all is.';

  @override
  Future<int> run() async {
    final agent = await _agent();
    final arguments = agent.installedArguments();
    if (arguments == null) {
      stdout.writeln('Not installed: `dmarks service install` runs the server at login.');
      return 1;
    }
    final state = await agent.state();
    final running = state.pid != null;
    stdout
      ..writeln('Agent  ${agent.plistPath}')
      ..writeln('Runs   ${arguments.join(' ')}')
      ..writeln('Log    ${agent.logPath}')
      ..writeln('State  ${_describe(state)}');
    final port = _portOf(arguments);
    final answer = port == null ? null : await _answer(port);
    stdout.writeln(answer ?? 'Not answering${port == null ? '' : ' on http://localhost:$port/'}');
    return running && answer != null ? 0 : 1;
  }
}

Future<LaunchAgent> _agent([DmarksPaths? paths]) async {
  final id = await Process.run('id', ['-u']);
  final uid = int.tryParse('${id.stdout}'.trim()) ?? (throw StateError('Cannot read the user id: ${id.stderr}'));
  return LaunchAgent(paths: paths ?? DmarksPaths.fromEnvironment(), uid: uid);
}

String _describe(AgentState state) {
  if (!state.loaded) return 'not loaded (log out and in, or run `dmarks service install`)';
  if (state.pid != null) return 'running, pid ${state.pid}';
  return '${state.state ?? 'not running'}, last exit code ${state.lastExitCode ?? 'unknown'}';
}

int? _portOf(List<String> arguments) {
  final i = arguments.indexOf('--port');
  return i < 0 || i + 1 >= arguments.length ? null : int.tryParse(arguments[i + 1]);
}

/// `Answers http://localhost:<port>/ (dmarks <version>)` when a dmarks
/// server answers there, trying for up to [wait]; else `null`.
Future<String?> _answer(int port, {Duration wait = Duration.zero}) async {
  final deadline = DateTime.now().add(wait);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
  try {
    while (true) {
      final version = await _infoVersion(client, port);
      if (version != null) return 'Answers http://localhost:$port/ (dmarks $version)';
      if (DateTime.now().isAfter(deadline)) return null;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  } finally {
    client.close(force: true);
  }
}

Future<String?> _infoVersion(HttpClient client, int port) async {
  try {
    final request = await client.getUrl(Uri.parse('http://localhost:$port/api/info'));
    final response = await request.close().timeout(const Duration(seconds: 2));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(await response.transform(utf8.decoder).join());
    return body is Map<String, Object?> ? body['version']?.toString() : null;
  } on IOException {
    return null;
  } on TimeoutException {
    return null;
  } on FormatException {
    return null;
  }
}
