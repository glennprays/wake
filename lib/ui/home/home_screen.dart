/// Home screen — "The Cadence Ladder".
///
/// Layout (top → bottom, per DESIGN_BRIEF §5):
///   • Status-bar safe area
///   • Header row: WAKE wordmark (Clash 700, .16 em) + `+` add button
///   • NextAlarmIndicator
///   • CadenceLadder (or empty-state invitation when no groups exist)
///   • Full-bleed 1 px border08 divider
///   • Group list rows (title · schedule summary · ARMED/OFF toggle)
///   • Home indicator (OS-level) safe area
///
/// Design laws enforced here:
///   Grayscale at rest — no color on this screen (dawn only on ringing).
///   Brightness = hierarchy — ladder encodes order; group rows encode state.
///   Voice: sentence case, no exclamation marks, action names only.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/next_alarm_provider.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/editor/editor_screen.dart';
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

    // Sort the ladder group's alarms by timeMinutes ascending, then rotate
    // so the "next" alarm (the one closest after now) is at index 0.
    final List<Alarm> ladderAlarms;
    if (ladderGroup != null && ladderGroup.alarms.isNotEmpty) {
      final sorted = List<Alarm>.from(ladderGroup.alarms)
        ..sort((a, b) => a.timeMinutes.compareTo(b.timeMinutes));

      // Find the index of the alarm that fires at or after wall-clock "now",
      // using the injected clock + zone (same as nextAlarmProvider) so the
      // rotation is deterministic under tests/goldens rather than real-time.
      final tzNow = tz.TZDateTime.from(
        ref.watch(clockProvider)(),
        ref.watch(timezoneLocationProvider)(),
      );
      final nowMinutes = tzNow.hour * 60 + tzNow.minute;
      int heroIndex = 0;
      for (var i = 0; i < sorted.length; i++) {
        if (sorted[i].timeMinutes >= nowMinutes) {
          heroIndex = i;
          break;
        }
      }
      // Rotate so the hero is at index 0.
      ladderAlarms = [
        ...sorted.sublist(heroIndex),
        ...sorted.sublist(0, heroIndex),
      ];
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
                _HeaderRow(),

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

class _HeaderRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // WAKE wordmark — Clash Display 700, .16 em tracking
        const Text('WAKE', style: tok.wordmark),

        const Spacer(),

        // + add button
        GestureDetector(
          onTap: () => _openEditor(context, null),
          behavior: HitTestBehavior.opaque,
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Text(
                '+',
                style: TextStyle(
                  fontFamily: 'GeneralSans',
                  fontWeight: FontWeight.w400,
                  fontSize: 28,
                  color: tok.text,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ],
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
                  if (context.mounted) {
                    _showError(context, e.toString());
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  String _buildSubtitle(AlarmGroup group) {
    final dayPart = _formatDays(group.repeatDays);
    final count = group.alarms.length;
    final nounPart = count == 1 ? '1 alarm' : '$count alarms';
    if (dayPart.isEmpty) return nounPart;
    return '$dayPart · $nounPart';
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
      return 'Mon–Fri';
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
          'Build your first wake sequence',
          style: tok.heading(color: tok.label),
        ),
        const SizedBox(height: 8),
        Text(
          'Tap + to create a chain of alarms that fires in sequence until you get up.',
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
          'No alarms armed',
          style: tok.heading(color: tok.label),
        ),
        const SizedBox(height: 8),
        Text(
          'Arm a sequence below to start the chain.',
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

// ─── Error display ────────────────────────────────────────────────────────────

void _showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message, style: tok.bodyStyle(color: tok.text)),
      backgroundColor: tok.surface,
      behavior: SnackBarBehavior.floating,
    ),
  );
}
