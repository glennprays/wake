/// First-run gate: persisted flag that tracks whether the user has completed
/// the permissions onboarding flow.
///
/// **Storage:** reuses the [AlarmRepository]'s Hive meta box via
/// [AlarmRepository.isOnboarded] / [AlarmRepository.setOnboarded].
/// No additional package is required.
///
/// **Routing:** [WakeApp] consumes [hasCompletedOnboardingProvider].
///   - `false` → [OnboardingScreen].
///   - `true`  → [HomeScreen].
///
/// When [OnboardingScreen] is dismissed (Continue tapped), it calls
/// `repo.setOnboarded()` and then `ref.invalidate(hasCompletedOnboardingProvider)`,
/// causing [WakeApp] to rebuild and switch to [HomeScreen].
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/state/alarm_repository_provider.dart';

part 'onboarding_provider.g.dart';

/// Whether the user has completed the first-run permissions onboarding.
///
/// Kept alive so the value is available for the lifetime of the app root
/// widget tree without being accidentally disposed.
@Riverpod(keepAlive: true)
Future<bool> hasCompletedOnboarding(Ref ref) async {
  final repo = await ref.watch(alarmRepositoryProvider.future);
  return repo.isOnboarded();
}
