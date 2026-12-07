import 'dart:io';

import 'package:dmarks/src/paths.dart';
import 'package:dmarks/src/service/launchd.dart';
import 'package:test/test.dart';

void main() {
  group('plist', () {
    test('runs the arguments at load, restarts after a failure, logs to one file', () {
      final plist = agentPlist(arguments: ['/u/bin/dmarks', 'serve', '--port', '8080'], log: '/u/.dmarks/dmarks.log');
      expect(plist, contains('<string>local.dmarks</string>'));
      expect(plist, contains('<key>RunAtLoad</key>\n  <true/>'));
      expect(plist, contains('<key>SuccessfulExit</key>\n    <false/>'));
      expect(RegExp('<string>/u/.dmarks/dmarks.log</string>').allMatches(plist), hasLength(2));
      expect(plistArguments(plist), ['/u/bin/dmarks', 'serve', '--port', '8080']);
    });

    test('escapes, and reads back, XML characters in paths', () {
      const args = ['/a & b/<dmarks>', '--db', '/x/"q".db'];
      final plist = agentPlist(arguments: args, log: '/l&g');
      expect(plist, contains('/a &amp; b/&lt;dmarks&gt;'));
      expect(plistArguments(plist), args);
    });
  });

  group('stableExecutable', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('dmarks_exe_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps a path as given, symlink and all', () {
      expect(
        stableExecutable(executable: '/u/bin/dmarks', resolved: '/opt/dmarks-1/bin/dmarks', path: ''),
        '/u/bin/dmarks',
      );
    });

    test('finds a bare name on PATH', () {
      File('${dir.path}/dmarks').writeAsStringSync('');
      expect(
        stableExecutable(executable: 'dmarks', resolved: '/opt/x/dmarks', path: '/nope:${dir.path}'),
        '${dir.path}/dmarks',
      );
      expect(stableExecutable(executable: 'dmarks', resolved: '/opt/x/dmarks', path: '/nope'), isNull);
    });

    test('is null under dart run', () {
      expect(stableExecutable(executable: '/sdk/bin/dart', resolved: '/sdk/bin/dart', path: ''), isNull);
    });
  });

  test('AgentState reads launchctl print', () {
    final state = AgentState.parse('''
gui/501/local.dmarks = {
	active count = 1
	path = /Users/u/Library/LaunchAgents/local.dmarks.plist
	state = running

	program = /u/bin/dmarks
	pid = 4242
	last exit code = (never exited)
}''');
    expect((state.loaded, state.state, state.pid, state.lastExitCode), (true, 'running', 4242, '(never exited)'));
  });

  group('LaunchAgent', () {
    late Directory home;
    late List<String> calls;
    late bool loaded;
    late LaunchAgent agent;

    setUp(() {
      home = Directory.systemTemp.createTempSync('dmarks_home_');
      calls = [];
      loaded = false;
      agent = LaunchAgent(
        paths: DmarksPaths(home: home.path),
        uid: 501,
        run: (exe, args) async {
          calls.add('$exe ${args.join(' ')}');
          var code = 0;
          switch (args.first) {
            case 'print':
              code = loaded ? 0 : 113;
            case 'bootstrap':
              loaded = true;
            case 'bootout':
              loaded = false;
          }
          return ProcessResult(0, code, loaded ? '\tstate = running\n\tpid = 7\n' : '', '');
        },
      );
    });
    tearDown(() => home.deleteSync(recursive: true));

    test('install writes the plist and loads it; again, it reloads', () async {
      await agent.install(['/u/bin/dmarks', 'serve']);
      expect(agent.installed, isTrue);
      expect(agent.installedArguments(), ['/u/bin/dmarks', 'serve']);
      expect(Directory('${home.path}/.dmarks').existsSync(), isTrue, reason: 'launchd does not create the log dir');
      expect(calls, ['launchctl print gui/501/local.dmarks', 'launchctl bootstrap gui/501 ${agent.plistPath}']);

      calls.clear();
      await agent.install(['/u/bin/dmarks', 'serve', '--port', '9000']);
      expect(calls, [
        'launchctl print gui/501/local.dmarks',
        'launchctl bootout gui/501/local.dmarks',
        'launchctl bootstrap gui/501 ${agent.plistPath}',
      ]);
      expect(agent.installedArguments(), contains('9000'));
      expect((await agent.state()).pid, 7);
    });

    test('uninstall unloads and removes; twice is harmless', () async {
      await agent.install(['/u/bin/dmarks', 'serve']);
      expect(await agent.uninstall(), isTrue);
      expect(agent.installed, isFalse);
      expect(loaded, isFalse);
      expect(await agent.uninstall(), isFalse);
      expect((await agent.state()).loaded, isFalse);
    });

    test('a launchctl failure is a LaunchctlError with its output', () async {
      final failing = LaunchAgent(
        paths: DmarksPaths(home: home.path),
        uid: 501,
        run: (exe, args) async => ProcessResult(0, args.first == 'print' ? 113 : 5, '', 'Bootstrap failed: 5'),
      );
      expect(
        () => failing.install(['/u/bin/dmarks']),
        throwsA(isA<LaunchctlError>().having((e) => e.message, 'message', contains('Bootstrap failed: 5'))),
      );
    });
  });
}
