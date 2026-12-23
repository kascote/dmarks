import 'package:model/model.dart';

/// The status line for [info], such as `v0.1.0 · SQLite 3.51.0`.
String describeInfo(ServerInfo info) => 'v${info.version} · SQLite ${info.sqlite}';
