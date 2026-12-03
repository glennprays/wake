/// Source of "the schedule may be stale" system events (time / zone / app
/// update / exact-alarm permission change).
///
/// A function provider, like `clockProvider`: production overrides it with the
/// platform channel stream; tests inject a controller's stream. Not a
/// `StreamProvider`: two identical consecutive events must both be delivered.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'system_events_provider.g.dart';

/// Opens a stream of system event action strings.
typedef SystemEventSource = Stream<String> Function();

@Riverpod(keepAlive: true)
SystemEventSource systemEventSource(Ref ref) =>
    () => const Stream<String>.empty();
