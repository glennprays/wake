import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/oem_guidance.dart';

void main() {
  test('Infinix gets its own three steps, matched case-insensitively', () {
    final g = oemGuidanceFor('INFINIX')!;
    expect(g.brand, 'Infinix');
    expect(g.steps, hasLength(3));
  });

  test('sub-brands map to their parent maker', () {
    expect(oemGuidanceFor(' Redmi ')!.brand, 'Xiaomi');
  });

  test('Transsion brands share one set of steps', () {
    expect(oemGuidanceFor('TECNO')!.steps, oemGuidanceFor('itel')!.steps);
  });

  test('makers without known background killing get no note', () {
    expect(oemGuidanceFor('Google'), isNull);
    expect(oemGuidanceFor(''), isNull);
    expect(oemGuidanceFor(null), isNull);
  });

  test('every known maker has 1–3 steps without exclamation marks', () {
    const keys = [
      'infinix', 'tecno', 'itel', 'xiaomi', 'redmi', 'poco', 'oppo', //
      'realme', 'oneplus', 'vivo', 'iqoo', 'samsung', 'huawei', 'honor',
    ];
    for (final key in keys) {
      final g = oemGuidanceFor(key);
      expect(g, isNotNull, reason: key);
      expect(g!.steps.length, inInclusiveRange(1, 3), reason: key);
      for (final step in g.steps) {
        expect(step, isNot(contains('!')), reason: key);
      }
    }
  });
}
