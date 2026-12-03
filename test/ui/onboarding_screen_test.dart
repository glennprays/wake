/// Widget tests for the permissions onboarding screen.
///
/// Coverage:
///   1. Renders all three rows in the not-granted state.
///   2. Tapping Allow on the Notifications row flips it to "Granted ✓"
///      (via the injected FakePermissionGate).
///   3. Step number is [tok.dormant] when not granted; [tok.accent] when granted.
///   4. Continue is DISABLED when required permissions are not granted.
///   5. Continue is ENABLED once Notifications + Exact alarms are both granted.
///
/// **Injection:** [permissionsGateProvider] is overridden with [FakePermissionGate];
/// [alarmRepositoryProvider] is overridden with [InMemoryAlarmRepository];
/// [alarmSchedulerProvider] is overridden with [FakeAlarmScheduler].
/// The onboarding screen is pumped directly (no routing through WakeApp).
///
/// **Async model:** the [PermissionsController] is an AsyncNotifier that
/// executes Future.wait on all three gate reads. Each pump drains pending
/// microtasks; five pumps is sufficient for the full provider chain.
///
/// **Animation:** disabled via MediaQueryData.disableAnimations.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/onboarding/onboarding_screen.dart';
import 'package:wake/ui/widgets/permission_row.dart';

import '../support/fake_permission_gate.dart';
import '../support/in_memory_alarm_repository.dart';

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap(
  Widget child, {
  FakePermissionGate? gate,
}) {
  final fakeGate = gate ?? FakePermissionGate();
  final repo = InMemoryAlarmRepository();
  return ProviderScope(
    overrides: [
      permissionsGateProvider.overrideWith((ref) => fakeGate),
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
      home: child,
    ),
  );
}

/// Pumps the widget tree until async Riverpod providers have resolved.
Future<void> _pumpAndLoad(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  // ── 1. Initial render — all not-granted ────────────────────────────────────

  group('initial render — all not-granted', () {
    testWidgets('shows three PermissionRow widgets', (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      expect(find.byType(PermissionRow), findsNWidgets(3));
    });

    testWidgets('shows headline copy', (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      expect(
        find.textContaining('Three settings so your alarms go off on time'),
        findsOneWidget,
      );
    });

    testWidgets('shows three Allow buttons', (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      // Three OutlinedButtons for the Allow actions.
      expect(find.text('Allow'), findsNWidgets(3));
    });

    testWidgets('does not show Granted text when all not-granted', (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      expect(find.textContaining('Granted'), findsNothing);
    });

    testWidgets('shows footnote copy', (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      expect(
        find.textContaining(
          'Without them, Android can hold an alarm back until the phone wakes up.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Infinix phone shows the Infinix steps only', (tester) async {
      final gate = FakePermissionGate()..manufacturer = 'INFINIX';
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      expect(find.textContaining('Infinix phones can close apps'),
          findsOneWidget);
      expect(find.textContaining('App launch'), findsOneWidget);
      expect(find.textContaining('Xiaomi'), findsNothing);
    });

    testWidgets('Xiaomi phone shows the Xiaomi steps', (tester) async {
      final gate = FakePermissionGate()..manufacturer = 'Xiaomi';
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      expect(find.textContaining('Autostart: turn on Wake'), findsOneWidget);
    });

    for (final maker in ['Google', null]) {
      testWidgets('maker $maker shows no background note', (tester) async {
        final gate = FakePermissionGate()..manufacturer = maker;
        await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
        await _pumpAndLoad(tester);

        expect(find.textContaining('can close apps in the background'),
            findsNothing);
        expect(find.textContaining('dontkillmyapp'), findsNothing);
      });
    }

    testWidgets('autostart action is hidden without an OEM manager',
        (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      expect(find.text('Open autostart settings ›'), findsNothing);
    });

    testWidgets('autostart action opens the OEM manager when available',
        (tester) async {
      final gate = FakePermissionGate()..autoStartAvailable_ = true;
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final action = find.text('Open autostart settings ›');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await _pumpAndLoad(tester);

      expect(gate.openAutoStartCalls, 1);
    });
  });

  // ── 2. Tapping Allow flips row to Granted ✓ ────────────────────────────────

  group('Allow taps flip rows', () {
    testWidgets('tapping Allow on Notifications shows Granted ✓',
        (tester) async {
      final gate = FakePermissionGate();
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      // Find the first Allow button (row 1 = Notifications).
      final allowButtons = find.text('Allow');
      expect(allowButtons, findsNWidgets(3));

      await tester.tap(allowButtons.first);
      await _pumpAndLoad(tester);

      expect(find.textContaining('Granted'), findsOneWidget);
      // Two Allow buttons remain (exact alarms + battery).
      expect(find.text('Allow'), findsNWidgets(2));
    });

    testWidgets('tapping Allow on all three rows shows three Granted ✓',
        (tester) async {
      final gate = FakePermissionGate();
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      // Tap each Allow in order.
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Allow').first);
        await _pumpAndLoad(tester);
      }

      expect(find.textContaining('Granted'), findsNWidgets(3));
      expect(find.text('Allow'), findsNothing);
    });
  });

  // ── 3. Step number color ────────────────────────────────────────────────────

  group('step number color', () {
    testWidgets('step number 1 is dormant when Notifications not granted',
        (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      // The step number "1" Text should have dormant color.
      final stepTexts = tester.widgetList<Text>(find.text('1')).toList();
      expect(stepTexts, isNotEmpty);
      final stepText = stepTexts.first;
      expect(stepText.style?.color, tok.dormant);
    });

    testWidgets('step number 1 is accent when Notifications granted',
        (tester) async {
      final gate = FakePermissionGate(
        notificationsStatus: PermissionStatus.granted,
      );
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final stepTexts = tester.widgetList<Text>(find.text('1')).toList();
      expect(stepTexts, isNotEmpty);
      final stepText = stepTexts.first;
      expect(stepText.style?.color, tok.accent);
    });

    testWidgets('step number 2 is dormant when Exact alarms not granted',
        (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      final stepTexts = tester.widgetList<Text>(find.text('2')).toList();
      expect(stepTexts, isNotEmpty);
      expect(stepTexts.first.style?.color, tok.dormant);
    });

    testWidgets('step number 2 is accent when Exact alarms granted',
        (tester) async {
      final gate = FakePermissionGate(
        exactAlarmStatus_: PermissionStatus.granted,
      );
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final stepTexts = tester.widgetList<Text>(find.text('2')).toList();
      expect(stepTexts, isNotEmpty);
      expect(stepTexts.first.style?.color, tok.accent);
    });
  });

  // ── 4. Continue button state ────────────────────────────────────────────────

  group('Continue button enablement', () {
    testWidgets('Continue is disabled when all perms not granted',
        (tester) async {
      await tester.pumpWidget(_wrap(const OnboardingScreen()));
      await _pumpAndLoad(tester);

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      // The last OutlinedButton in the tree is Continue (rows use it too, but
      // Continue is rendered after the scrollable content).
      final continueButton = buttons.last;
      expect(continueButton.onPressed, isNull);
    });

    testWidgets('Continue is disabled when only Notifications granted',
        (tester) async {
      final gate = FakePermissionGate(
        notificationsStatus: PermissionStatus.granted,
      );
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      final continueButton = buttons.last;
      expect(continueButton.onPressed, isNull);
    });

    testWidgets(
        'Continue is enabled when Notifications + Exact alarms granted',
        (tester) async {
      final gate = FakePermissionGate(
        notificationsStatus: PermissionStatus.granted,
        exactAlarmStatus_: PermissionStatus.granted,
      );
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      final continueButton = buttons.last;
      expect(continueButton.onPressed, isNotNull);
    });

    testWidgets(
        'Continue is enabled when all three permissions are granted',
        (tester) async {
      final gate = FakePermissionGate(
        notificationsStatus: PermissionStatus.granted,
        exactAlarmStatus_: PermissionStatus.granted,
        batteryOptimizationStatus_: PermissionStatus.granted,
      );
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      final continueButton = buttons.last;
      expect(continueButton.onPressed, isNotNull);
    });

    testWidgets(
        'tapping Allow on first two rows enables Continue',
        (tester) async {
      final gate = FakePermissionGate();
      await tester.pumpWidget(_wrap(const OnboardingScreen(), gate: gate));
      await _pumpAndLoad(tester);

      // Tap Notifications Allow.
      await tester.tap(find.text('Allow').first);
      await _pumpAndLoad(tester);

      // Tap Exact alarms Allow.
      await tester.tap(find.text('Allow').first);
      await _pumpAndLoad(tester);

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      final continueButton = buttons.last;
      expect(continueButton.onPressed, isNotNull);
    });
  });
}
