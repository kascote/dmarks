import 'dart:io' as io;

import 'package:dmarks/dmarks.dart';

Future<int> main(List<String> arguments) async {
  var exitCode = 0;

  final app = App();
  exitCode = await app.run(arguments);

  return Future.wait<void>([io.stdout.close(), io.stderr.close()]).then<int>((_) => io.exit(exitCode));
}
