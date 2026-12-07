// Punycode (RFC 3492), the encoding of internationalized domain labels.

const _base = 36;
const _tMin = 1;
const _tMax = 26;
const _skew = 38;
const _damp = 700;
const _initialBias = 72;
const _initialN = 0x80;

/// Encodes one domain label, without the `xn--` prefix: `bücher` →
/// `bcher-kva`.
String punycodeEncode(String label) {
  final input = label.runes.toList();
  final out = StringBuffer();
  for (final c in input) {
    if (c < 0x80) out.writeCharCode(c);
  }
  final basic = out.length;
  if (basic > 0) out.write('-');

  var handled = basic;
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  while (handled < input.length) {
    final next = input.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (next - n) * (handled + 1);
    n = next;
    for (final c in input) {
      if (c < n) delta++;
      if (c != n) continue;
      _writeNumber(out, delta, bias);
      bias = _adapt(delta, handled + 1, first: handled == basic);
      delta = 0;
      handled++;
    }
    delta++;
    n++;
  }
  return out.toString();
}

/// Writes [value] as a generalized variable-length integer.
void _writeNumber(StringBuffer out, int value, int bias) {
  var q = value;
  for (var k = _base; ; k += _base) {
    final t = (k - bias).clamp(_tMin, _tMax);
    if (q < t) break;
    out.writeCharCode(_digit(t + (q - t) % (_base - t)));
    q = (q - t) ~/ (_base - t);
  }
  out.writeCharCode(_digit(q));
}

int _adapt(int delta, int points, {required bool first}) {
  var d = first ? delta ~/ _damp : delta ~/ 2;
  d += d ~/ points;
  var k = 0;
  while (d > ((_base - _tMin) * _tMax) ~/ 2) {
    d ~/= _base - _tMin;
    k += _base;
  }
  return k + (_base - _tMin + 1) * d ~/ (d + _skew);
}

/// 0–25 → `a`–`z`, 26–35 → `0`–`9`.
int _digit(int d) => d < 26 ? 0x61 + d : 0x30 + d - 26;
