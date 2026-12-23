import 'dart:io';

import '../paths.dart';

/// The launchd label of the agent that runs `dmarks serve`.
const agentLabel = 'local.dmarks';

/// Runs a program and gives its result; [Process.run] but replaceable in
/// tests.
typedef RunProcess = Future<ProcessResult> Function(String executable, List<String> arguments);

/// What `launchctl` says about the agent.
final class AgentState {
  const new({required this.loaded, this.state, this.pid, this.lastExitCode});

  /// Parses `launchctl print` output.
  factory parse(String text) {
    String? field(String name) => RegExp('^\\s*$name = (.+)\$', multiLine: true).firstMatch(text)?.group(1)?.trim();
    return AgentState(
      loaded: true,
      state: field('state'),
      pid: int.tryParse(field('pid') ?? ''),
      lastExitCode: field('last exit code'),
    );
  }

  static const notLoaded = AgentState(loaded: false);

  final bool loaded;

  /// `running`, `not running`, ...
  final String? state;
  final int? pid;

  /// As launchctl words it: `0`, `1`, `(never exited)`, ...
  final String? lastExitCode;
}

/// The launchd user agent that keeps `dmarks serve` running from login: a
/// plist where [DmarksPaths.launchAgent] says, loaded with `launchctl`.
final class LaunchAgent {
  new({required DmarksPaths paths, required int uid, RunProcess? run})
    : plistPath = paths.launchAgent(agentLabel),
      logPath = paths.serverLog,
      _domain = 'gui/$uid',
      _run = run ?? Process.run;

  final String plistPath;

  /// Where the server's output goes (launchd does not rotate it).
  final String logPath;

  final String _domain;
  final RunProcess _run;

  bool get installed => File(plistPath).existsSync();

  /// Writes the plist for [arguments] (the program and its arguments) and
  /// (re)loads the agent, which starts it; when it was running, it stops
  /// first, so this is also how an upgraded binary is picked up. Throws a
  /// [LaunchctlError] when launchctl refuses.
  Future<void> install(List<String> arguments) async {
    File(logPath).parent.createSync(recursive: true);
    File(plistPath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(agentPlist(arguments: arguments, log: logPath));
    await _bootout();
    await _launchctl(['bootstrap', _domain, plistPath]);
  }

  /// Stops the agent and removes its plist. Whether it was installed.
  Future<bool> uninstall() async {
    await _bootout();
    final file = File(plistPath);
    if (!file.existsSync()) return false;
    file.deleteSync();
    return true;
  }

  Future<AgentState> state() async {
    final result = await _run('launchctl', ['print', '$_domain/$agentLabel']);
    return result.exitCode == 0 ? AgentState.parse('${result.stdout}') : AgentState.notLoaded;
  }

  /// The program arguments in the installed plist, if it is there.
  List<String>? installedArguments() {
    final file = File(plistPath);
    return file.existsSync() ? plistArguments(file.readAsStringSync()) : null;
  }

  /// Unloads the agent if it is loaded (stopping the server).
  Future<void> _bootout() async {
    if ((await state()).loaded) await _launchctl(['bootout', '$_domain/$agentLabel']);
  }

  Future<void> _launchctl(List<String> arguments) async {
    final result = await _run('launchctl', arguments);
    if (result.exitCode != 0) throw LaunchctlError(arguments, '${result.stderr}${result.stdout}'.trim());
  }
}

final class LaunchctlError implements Exception {
  const new(this.arguments, this.output);

  final List<String> arguments;
  final String output;

  String get message => '`launchctl ${arguments.join(' ')}` failed${output.isEmpty ? '' : ': $output'}';

  @override
  String toString() => message;
}

/// The agent's plist: runs [arguments] at load (login), restarts it when it
/// exits with an error (not after a clean stop), output to [log].
String agentPlist({required List<String> arguments, required String log}) {
  final args = arguments.map((a) => '    <string>${_xml(a)}</string>').join('\n');
  return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$agentLabel</string>
  <key>ProgramArguments</key>
  <array>
$args
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>StandardOutPath</key>
  <string>${_xml(log)}</string>
  <key>StandardErrorPath</key>
  <string>${_xml(log)}</string>
</dict>
</plist>
''';
}

/// The `ProgramArguments` of a plist [agentPlist] wrote.
List<String>? plistArguments(String plist) {
  final array = RegExp(r'<key>ProgramArguments</key>\s*<array>(.*?)</array>', dotAll: true).firstMatch(plist);
  if (array == null) return null;
  return [for (final m in RegExp('<string>(.*?)</string>', dotAll: true).allMatches(array[1]!)) _unxml(m[1]!)];
}

String _xml(String text) =>
    text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _unxml(String text) => text
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// The current user's numeric id, from `id -u`.
Future<int> currentUid({RunProcess run = Process.run}) async {
  final id = await run('id', const ['-u']);
  return int.tryParse('${id.stdout}'.trim()) ?? (throw StateError('Cannot read the user id: ${id.stderr}'));
}

/// The path this binary was started by, symlinks kept (so the agent keeps
/// working after the symlink is pointed at a newer bundle): [executable]
/// as given when it has a `/`, else found on [path] (`$PATH`). `null` when
/// running from source (`dart run`), or when it cannot be found.
String? stableExecutable({required String executable, required String resolved, required String? path}) {
  if (resolved.split('/').last == 'dart') return null;
  if (executable.contains('/')) return File(executable).absolute.path;
  for (final dir in (path ?? '').split(':')) {
    if (dir.isEmpty) continue;
    final candidate = File('$dir/$executable');
    if (candidate.existsSync()) return candidate.absolute.path;
  }
  return null;
}
