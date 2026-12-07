import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets.g.dart';
import 'hash.dart';
import 'mime.dart';

class Asset {
  const Asset(this.contentType, this.etag, this.bytes);

  final String contentType;
  final String etag;
  final Uint8List bytes;
}

/// Where the web UI comes from: compiled into the binary, or a directory.
abstract interface class AssetSource {
  /// [path] is absolute within the site, e.g. `/index.html`.
  Asset? lookup(String path);

  String get description;
}

/// The files `tool/embed.dart` compiled into `assets.g.dart`. Each one is
/// decoded on first request and kept.
class EmbeddedAssets implements AssetSource {
  final _decoded = <String, Asset>{};

  @override
  String get description => 'embedded (${embeddedAssets.length} files)';

  @override
  Asset? lookup(String path) {
    final cached = _decoded[path];
    if (cached != null) return cached;
    final entry = embeddedAssets[path];
    if (entry == null) return null;
    final (type, etag, data) = entry;
    return _decoded[path] = Asset(type, etag, base64Decode(data));
  }
}

/// Reads from disk on every request, so edits under `web/` show on reload
/// without regenerating. For development only.
class DirectoryAssets implements AssetSource {
  DirectoryAssets(String dir) : root = Directory(dir).absolute;

  final Directory root;

  @override
  String get description => 'from ${root.path}';

  @override
  Asset? lookup(String path) {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.any((s) => s == '..' || s.startsWith('.'))) return null;
    final file = File([root.path, ...segments].join(Platform.pathSeparator));
    if (!file.existsSync()) return null;
    final bytes = file.readAsBytesSync();
    return Asset(contentTypeFor(path), fnv1a64(bytes), bytes);
  }
}
