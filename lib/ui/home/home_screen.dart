/// Home screen — "The Cadence Ladder".
///
/// Layout (top → bottom, per DESIGN_BRIEF §5):
///   • Status-bar safe area
///   • Header row: WAKE wordmark (Clash 700, .16 em) + `⋯` (export/import) +
///     `+` add button
///   • NextAlarmIndicator
///   • CadenceLadder (or empty-state invitation when no groups exist)
///   • Full-bleed 1 px border08 divider
///   • Group list rows (title · schedule summary · ARMED/OFF toggle); long-press
///     opens Test now / Skip next / Delete
///   • Home indicator (OS-level) safe area
///
/// Design laws enforced here:
///   Grayscale at rest — no color on this screen (dawn only on ringing).
///   Brightness = hierarchy — ladder encodes order; group rows encode state.
///   Voice: sentence case, no exclamation marks, action names only.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/config_io.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/scheduling_planner.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/config_transfer_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/next_alarm_provider.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/editor/editor_screen.dart';
import 'package:wake/ui/widgets/action_error.dart';
import 'package:wake/ui/widgets/action_sheet.dart';
import 'package:wake/ui/widgets/cadence_ladder.dart';
import 'package:wake/ui/widgets/next_alarm_indicator.dart';
import 'package:wake/ui/widgets/wake_toggle.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(groupListProvider);

    return Scaffold(
      backgroundColor: tok.bgNight,
      body: SafeArea(
        child: groupsAsync.when(
          data: (groups) => _HomeBody(groups: groups),
          loading: () => const _HomeLoading(),
          error: (e, _) => _HomeError(message: e.toString()),
        ),
      ),
    );
  }
}

// ─── Body ─────────────────────────────────────────────────────────────────────

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.groups});

  final List<AlarmGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nextAlarm = ref.watch(nextAlarmProvider);

    // Find the armed group whose id matches the next alarm so we can show
    // its full chain in the ladder. Fall back to the first armed group.
    final armedGroups = groups.where((g) => g.enabled).toList();
    AlarmGroup? ladderGroup;
    if (nextAlarm != null) {
      final match = armedGroups.where((g) => g.id == nextAlarm.groupId);
      ladderGroup = match.isNotEmpty ? match.first : armedGroups.firstOrNull;
    } else {
      ladderGroup = armedGroups.firstOrNull;
    }

    // The ladder is the ladder group's real plan in fire order (skips,
    // disabled alarms and recurrence applied), using the injected clock + zone
    // (same as nextAlarmProvider) so it is deterministic under tests/goldens.
    ref.watch(minuteTickProvider);
    final List<Alarm> ladderAlarms;
    if (ladderGroup != null) {
      final location = ref.watch(timezoneLocationProvider)();
      final tzNow = tz.TZDateTime.from(ref.watch(clockProvider)(), location);
      final plan = planGroup(ladderGroup, location: location, now: tzNow)
        ..sort((a, b) => a.fireAtUtc.compareTo(b.fireAtUtc));
      final byId = {for (final a in ladderGroup.alarms) a.id: a};
      ladderAlarms = [for (final s in plan) ?byId[s.alarmId]];
    } else {
      ladderAlarms = [];
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              tok.homePaddingH,
              tok.homePaddingTop,
              tok.homePaddingH,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Header row ──────────────────────────────────────────
                _HeaderRow(groups: groups),

                const SizedBox(height: 20),

                // ── Next alarm indicator ─────────────────────────────────
                const NextAlarmIndicator(),

                const SizedBox(height: 24),

                // ── Cadence Ladder or empty state ──────────────────────
                if (groups.isEmpty)
                  _EmptyState()
                else if (ladderAlarms.isEmpty)
                  _NoArmedState()
                else
                  CadenceLadder(alarms: ladderAlarms),

                const SizedBox(height: 28),
              ],
            ),
          ),
        ),

        // ── Full-bleed section divider ─────────────────────────────────
        if (groups.isNotEmpty)
          const SliverToBoxAdapter(
            child: Divider(height: 1, thickness: 1, color: tok.border08),
          ),

        // ── Group list ─────────────────────────────────────────────────
        if (groups.isNotEmpty)
          SliverList.separated(
            itemCount: groups.length,
            separatorBuilder: (_, _) => const Divider(
              height: 1,
              thickness: 1,
              color: tok.border06,
              indent: tok.homePaddingH,
            ),
            itemBuilder: (context, i) => _GroupRow(group: groups[i]),
          ),

        // ── Bottom padding ─────────────────────────────────────────────
        const SliverToBoxAdapter(
          child: SizedBox(height: tok.homePaddingBottom),
        ),
      ],
    );
  }
}

// ─── Header row ───────────────────────────────────────────────────────────────

class _HeaderRow extends ConsumerWidget {
  const _HeaderRow({required this.groups});

  final List<AlarmGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // WAKE wordmark — Clash Display 700, .16 em tracking
        const Text('WAKE', style: tok.wordmark),

        const Spacer(),

        // ⋯ export / import
        _HeaderButton(
          glyph: '⋯',
          onTap: () => showActionSheet(
            context,
            title: 'Sequences',
            actions: [
              (label: 'Export sequences', onTap: () => _export(context, ref)),
              (label: 'Import sequences', onTap: () => _import(context, ref)),
            ],
          ),
        ),

        // + add button
        _HeaderButton(glyph: '+', onTap: () => _openEditor(context, null)),
      ],
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final bytes = utf8.encode(exportConfig(groups));
    final saved = await ref.read(saveConfigFileProvider)(
      'wake-config.json',
      bytes,
    );
    if (saved && context.mounted) {
      showWakeSnack(context, 'Exported ${_sequences(groups.length)}');
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final text = await ref.read(pickConfigFileProvider)();
    if (text == null) return;
    try {
      final n = await ref
          .read(groupListProvider.notifier)
          .importGroups(importConfig(text));
      if (context.mounted) {
        showWakeSnack(
          context,
          'Imported ${_sequences(n)}. They are off until you switch them on.',
        );
      }
    } on ConfigImportException {
      if (context.mounted) {
        showWakeSnack(context, "Can't import that file. Pick a Wake export.");
      }
    }
  }

  static String _sequences(int n) => n == 1 ? '1 sequence' : '$n sequences';
}

/// A 44×44 header glyph button.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.glyph, required this.onTap});

  final String glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Text(
            glyph,
            style: const TextStyle(
              fontFamily: 'GeneralSans',
              fontWeight: FontWeight.w400,
              fontSize: 28,
              color: tok.text,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Group row ─────────────────────────────────────────────────────────────────

class _GroupRow extends ConsumerWidget {
  const _GroupRow({required this.group});

  final AlarmGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitle = _buildSubtitle(group);

    return GestureDetector(
      onTap: () => _openEditor(context, group.id),
      onLongPress: () => _showActions(context, ref),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: tok.homePaddingH,
          vertical: 14,
        ),
        child: Row(
          children: [
            // ── Left: title + schedule summary ────────────────────────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name, style: tok.titleStyle(size: 16)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: tok.bodyStyle(size: 13)),
                ],
              ),
            ),
            const SizedBox(width: 16),

            // ── Right: ARMED/OFF + toggle ─────────────────────────────
            WakeToggle(
              value: group.enabled,
              onChanged: (armed) async {
                try {
                  await ref
                      .read(groupListProvider.notifier)
                      .setArmed(group, armed);
                } on Exception catch (e) {
                  if (context.mounted) showArmError(context, ref, e);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showActions(BuildContext context, WidgetRef ref) {
    final groups = ref.read(groupListProvider.notifier);
    Future<void> guarded(Future<void> Function() action) async {
      try {
        await action();
      } on Exception catch (e) {
        if (context.mounted) showArmError(context, ref, e);
      }
    }

    showActionSheet(
      context,
      title: group.name,
      actions: [
        (label: 'Test now', onTap: () => guarded(() => groups.testGroup(group))),
        if (group.enabled && group.repeatDays.isNotEmpty)
          group.skipDate == null
              ? (
                  label: 'Skip next',
                  onTap: () => guarded(() => groups.skipNext(group.id)),
                )
              : (
                  label: 'Undo skip',
                  onTap: () => guarded(() => groups.clearSkip(group.id)),
                ),
        (label: 'Delete', onTap: () => _confirmDelete(context, ref)),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tok.surface,
        title: Text('Delete ${group.name}?', style: tok.titleStyle()),
        content: Text(
          'Its alarms will stop.',
          style: tok.bodyStyle(size: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel',
                style: tok.buttonStyle(size: 13, color: tok.label)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Delete', style: tok.buttonStyle(size: 13)),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(groupListProvider.notifier).deleteGroup(group.id);
    }
  }

  String _buildSubtitle(AlarmGroup group) {
    final dayPart = _formatDays(group.repeatDays);
    final count = group.alarms.length;
    final nounPart = count == 1 ? '1 alarm' : '$count alarms';
    final base = dayPart.isEmpty ? nounPart : '$dayPart · $nounPart';
    final skip = group.skipDate;
    if (skip == null) return base;
    // skipDate is a calendar date stored as UTC midnight: read its weekday in
    // UTC.
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '$base · skips ${names[skip.toUtc().weekday - 1]}';
  }

  String _formatDays(Set<Weekday> days) {
    if (days.isEmpty) return '';
    const allWeekdays = {
      Weekday.monday,
      Weekday.tuesday,
      Weekday.wednesday,
      Weekday.thursday,
      Weekday.friday,
    };
    const allWeekend = {Weekday.saturday, Weekday.sunday};
    const all = {
      Weekday.monday,
      Weekday.tuesday,
      Weekday.wednesday,
      Weekday.thursday,
      Weekday.friday,
      Weekday.saturday,
      Weekday.sunday,
    };
    if (days.containsAll(all) && days.length == 7) return 'Every day';
    if (days.containsAll(allWeekdays) &&
        !days.contains(Weekday.saturday) &&
        !days.contains(Weekday.sunday)) {
      return 'Mon to Fri';
    }
    if (days.containsAll(allWeekend) && days.length == 2) return 'Weekends';

    const abbr = {
      Weekday.monday: 'Mon',
      Weekday.tuesday: 'Tue',
      Weekday.wednesday: 'Wed',
      Weekday.thursday: 'Thu',
      Weekday.friday: 'Fri',
      Weekday.saturday: 'Sat',
      Weekday.sunday: 'Sun',
    };
    final sorted = Weekday.values.where(days.contains).toList();
    return sorted.map((d) => abbr[d]!).join(', ');
  }
}

// ─── Empty / no-armed states ──────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No alarms yet',
          style: tok.heading(color: tok.label),
        ),
        const SizedBox(height: 8),
        Text(
          'Tap + to set a few alarms a couple of minutes apart. They keep going until you stop them.',
          style: tok.bodyStyle(size: 14, color: tok.dormant),
        ),
      ],
    );
  }
}

class _NoArmedState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Nothing armed',
          style: tok.heading(color: tok.label),
        ),
        const SizedBox(height: 8),
        Text(
          'Switch one on below.',
          style: tok.bodyStyle(size: 14, color: tok.dormant),
        ),
      ],
    );
  }
}

// ─── Loading / error ──────────────────────────────────────────────────────────

class _HomeLoading extends StatelessWidget {
  const _HomeLoading();

  @override
  Widget build(BuildContext context) {
    // Static loading state — no animation so widget tests settle without
    // infinite ticker-driven frame loops.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        tok.homePaddingH,
        tok.homePaddingTop,
        tok.homePaddingH,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('WAKE', style: tok.wordmark),
          const SizedBox(height: 48),
          Text('Loading', style: tok.bodyStyle(color: tok.dormant)),
        ],
      ),
    );
  }
}

class _HomeError extends StatelessWidget {
  const _HomeError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(tok.homePaddingH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Can't load alarms", style: tok.titleStyle()),
          const SizedBox(height: 8),
          Text(message, style: tok.bodyStyle()),
        ],
      ),
    );
  }
}

// ─── Navigation helper ────────────────────────────────────────────────────────

void _openEditor(BuildContext context, String? groupId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EditorScreen(groupId: groupId),
    ),
  );
}
