/// Riverpod provider for the app's single [AlarmRepository] instance.
///
/// Kept alive for the lifetime of the app (keepAlive: true) so the Hive boxes
/// are never closed mid-session.
///
/// **Production:** the default implementation calls [AlarmRepository.init]
/// which in turn calls [Hive.initFlutter]. This must run after
/// [WidgetsFlutterBinding.ensureInitialized], which [bootstrapWake] guarantees.
///
/// **Tests:** override at [ProviderContainer] construction with a repo that
/// has already been initialized against a temp directory:
/// ```dart
/// alarmRepositoryProvider.overrideWith((ref) async => myTempRepo)
/// ```
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/data/alarm_repository.dart';

part 'alarm_repository_provider.g.dart';

@Riverpod(keepAlive: true)
Future<AlarmRepository> alarmRepository(Ref ref) async {
  final repo = AlarmRepository();
  await repo.init();
  ref.onDispose(repo.close);
  return repo;
}
