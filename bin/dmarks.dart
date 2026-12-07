import 'dart:io';

import 'package:dmarks/dmarks.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args);
}
