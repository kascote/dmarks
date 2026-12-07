/// FNV-1a 64-bit, used for ETags. Not cryptographic; only needs to change
/// when the content does.
String fnv1a64(List<int> bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h ^= b;
    h *= 0x100000001b3; // wraps mod 2^64 on the native VM
  }
  String hex32(int v) => v.toUnsigned(32).toRadixString(16).padLeft(8, '0');
  return hex32(h >> 32) + hex32(h); // ints are signed: format as two halves
}
