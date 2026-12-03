/// Golden test for the permissions onboarding screen.
///
/// Renders a mixed state (Notifications granted, exact alarms and battery
/// optimization not granted) at a phone-sized surface (393×852) and compares
/// to the baseline PNG at test/ui/goldens/onboarding_mixed.png.
///
/// **Font loading:** bundled OTF fonts are loaded via [FontLoader] so the
/// golden captures the real Clash Display + General Sans typefaces.
///
/// **Animations:** disabled via MediaQueryData.disableAnimations for a
/// deterministic pixel snapshot.
///
/// **Generating / updating the baseline:**
///   flutter test --update-goldens test/ui/onboarding_screen_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/onboarding_screen_golden_test.dart
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/onboarding/onboarding_screen.dart';

import '../support/fake_permission_gate.dart';
import '../support/in_memory_alarm_repository.dart';

// ─── Font loading ─────────────────────────────────────────────────────────────

Future<void> _loadFonts() async {
  final fontData = <String, List<String>>{
    'ClashDisplay': [
      'assets/fonts/ClashDisplay-Semibold.otf',
      'assets/fonts/ClashDisplay-Bold.otf',
    ],
    'GeneralSans': [
      'assets/fonts/GeneralSans-Regular.otf',
      'assets/fonts/GeneralSans-Medium.otf',
      'assets/fonts/GeneralSans-Semibold.otf',
    ],
  };

  for (final entry in fontData.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      loader.addFont(
        rootBundle.load(path).then((data) => data.buffer.asByteData()),
      );
    }
    await loader.load();
  }
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap(FakePermissionGate gate) {
  final repo = InMemoryAlarmRepository();
  return ProviderScope(
    overrides: [
      permissionsGateProvider.overrideWith((ref) => gate),
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => FakeAlarmScheduler()),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const OnboardingScreen(),
    ),
  );
}

// ─── Golden tests ─────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // Phone-sized surface: 393×852 logical pixels at 3× density.
  const phoneSize = Size(393, 852);

  testWidgets('golden: onboarding — mixed state', (tester) async {
    // Mixed state: Notifications granted, exact alarms + battery not granted.
    final gate = FakePermissionGate(
      notificationsStatus: PermissionStatus.granted,
    )..manufacturer = 'INFINIX';

    tester.view.physicalSize = phoneSize * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(gate));

    // Six pumps let the PermissionsController AsyncNotifier fully resolve.
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/onboarding_mixed.png'),
    );
  });
}
