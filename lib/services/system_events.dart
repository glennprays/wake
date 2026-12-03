/// Dart end of the native `SystemEventReceiver` bridge.
library;

import 'dart:async';

import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.glennpray.wake/system_events');

StreamController<String>? _events;

/// Broadcast stream of system event actions forwarded by the native receiver
/// (`TIMEZONE_CHANGED`, `TIME_SET`, `MY_PACKAGE_REPLACED`, exact-alarm
/// permission change). Each event means "reconcile the schedule".
Stream<String> platformSystemEvents() {
  final existing = _events;
  if (existing != null) return existing.stream;
  final controller = StreamController<String>.broadcast();
  _events = controller;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'changed') {
      controller.add(call.arguments as String? ?? '');
    }
  });
  return controller.stream;
}
