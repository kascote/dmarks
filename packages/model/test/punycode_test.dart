import 'package:model/src/punycode.dart';
import 'package:test/test.dart';

void main() {
  test('punycodeEncode matches RFC 3492 and known IDNs', () {
    const cases = {
      'bücher': 'bcher-kva',
      'münchen': 'mnchen-3ya',
      'mañana': 'maana-pta',
      'ドメイン名例': 'eckwd4c7cu47r2wf',
      'ü': 'tda',
      // RFC 3492 7.1 (B) Chinese (simplified), (L) Japanese.
      '他们为什么不说中文': 'ihqwcrb4cv8a8dqg056pqjye',
      '3年B組金八先生': '3B-ww4c5e180e575a65lsy2b',
    };
    cases.forEach((input, expected) => expect(punycodeEncode(input), expected, reason: input));
  });

  test('punycodeDecode reverses punycodeEncode', () {
    for (final label in ['bücher', 'münchen', 'mañana', 'ドメイン名例', 'ü', '他们为什么不说中文', '3年B組金八先生']) {
      expect(punycodeDecode(punycodeEncode(label)), label);
    }
  });

  test('punycodeDecode rejects malformed input', () {
    expect(() => punycodeDecode('abc-!'), throwsFormatException);
    expect(() => punycodeDecode('kva-9'), throwsFormatException);
  });
}
