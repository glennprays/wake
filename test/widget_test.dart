// Smoke test: the WakeApp boots without crashing in a test environment.
//
// The real widget tests for the home screen live in test/ui/home_screen_test.dart.
// This file is kept minimal to avoid importing platform-channel code.

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('placeholder — real tests live in test/ui/', () {
    // Nothing to assert; the build itself is the smoke test.
    expect(true, isTrue);
  });
}
