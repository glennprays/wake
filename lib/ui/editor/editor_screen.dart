/// Group Editor screen.
///
/// Sections (top → bottom, each preceded by a `.14 em` uppercase label):
///   GENERATE → START / EVERY / COUNT fields + "Generate sequence" button.
///   SEQUENCE → reorderable alarm-time list + "+ add alarm" ghost action.
///   REPEAT   → 7-day picker (M T W T F · S S).
///   WHEN IT RINGS → dismiss-mode segmented + wake-proof type + settings rows.
///
/// All state is owned by [GroupEditorController]; this widget is pure
/// presentation. No scheduling, persistence, or OS imports here.
///
/// **Time picker:** uses [showTimePicker] wrapped in a dark-theme [Theme]
/// override so it stays grayscale-at-rest (white accent, surface background).
/// We chose this over a custom wheel because Flutter's M3 picker handles
/// accessibility and input modes out of the box, and the override keeps the
/// design token contract. It opens on the dial; the keyboard icon switches to
/// typing the time.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/sound_catalog.dart';
import 'package:wake/state/editor_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/editor/sound_picker_screen.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/ui/widgets/action_error.dart';
import 'package:wake/ui/widgets/day_picker.dart';
import 'package:wake/ui/widgets/generator_field.dart';
import 'package:wake/ui/widgets/section_label.dart';
import 'package:wake/ui/widgets/segmented_control.dart';
import 'package:wake/ui/widgets/wake_toggle.dart';

// ─── Screen ───────────────────────────────────────────────────────────────────

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, this.groupId});

  /// Null → create new sequence. Non-null → edit existing group.
  final String? groupId;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late final TextEditingController _nameController;

  // Whether the name controller has been seeded from the provider.
  bool _nameInitialized = false;

  // Generator local state (not stored in the draft until Generate is tapped).
  int _startMinutes = 360; // 06:00 default
  int _intervalMinutes = 7;
  int _count = 5;

  // Scan was picked but the camera was refused: Scan stays unselected and a
  // hint points at the fix.
  bool _cameraRefused = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  // ─── Provider handles ──────────────────────────────────────────────────────

  GroupEditorControllerProvider get _provider =>
      groupEditorControllerProvider(groupId: widget.groupId);

  GroupEditorController get _notifier => ref.read(_provider.notifier);

  // ─── Actions ───────────────────────────────────────────────────────────────

  Future<void> _handleSave() async {
    try {
      await _notifier.save();
    } on Exception catch (e) {
      // The edit of an armed group was not persisted: stay on the editor.
      if (mounted) showArmError(context, ref, e);
      return;
    }
    // Use canPop so that in tests (single-route stack) the pop is skipped
    // and SystemNavigator.pop is never triggered, keeping the fake-async pump
    // loop from stalling.
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _generateSequence() async {
    await _notifier.generateSequence(
      startMinutes: _startMinutes,
      intervalMinutes: _intervalMinutes,
      count: _count,
    );
  }

  /// Scan needs the camera: ask the first time it is picked (never at
  /// install). Refused → keep the previous type so the group can still be
  /// stopped, and show how to turn the camera on.
  Future<void> _setWakeProofType(WakeProofType type) async {
    if (type == WakeProofType.qr) {
      final status = await ref.read(permissionsGateProvider).requestCamera();
      if (!mounted) return;
      if (status != PermissionStatus.granted) {
        setState(() => _cameraRefused = true);
        return;
      }
    }
    setState(() => _cameraRefused = false);
    _notifier.setWakeProofType(type);
  }

  Future<void> _pickStartTime() async {
    final initial = TimeOfDay(
      hour: _startMinutes ~/ 60,
      minute: _startMinutes % 60,
    );
    final picked = await _showDarkTimePicker(context, initial);
    if (picked != null && mounted) {
      setState(() {
        _startMinutes = picked.hour * 60 + picked.minute;
      });
    }
  }

  Future<void> _pickInterval() async {
    final v = await _showIntDialog(
      label: 'Minutes between alarms',
      initial: _intervalMinutes,
      min: 1,
      max: 120,
    );
    if (v != null && mounted) setState(() => _intervalMinutes = v);
  }

  Future<void> _pickCount() async {
    final v = await _showIntDialog(
      label: 'How many alarms',
      initial: _count,
      min: 1,
      max: 20,
    );
    if (v != null && mounted) setState(() => _count = v);
  }

  Future<void> _addAlarm() async {
    final initial = TimeOfDay(
      hour: _startMinutes ~/ 60,
      minute: _startMinutes % 60,
    );
    final picked = await _showDarkTimePicker(context, initial);
    if (picked != null && mounted) {
      await _notifier.addAlarm(picked.hour * 60 + picked.minute);
    }
  }

  Future<void> _editAlarmLabel(Alarm alarm) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _TextEntryDialog(
        title: 'Alarm name',
        initial: alarm.label ?? '',
        hint: 'e.g. Feet on the floor',
        maxLength: 40,
      ),
    );
    if (result != null && mounted) _notifier.setAlarmLabel(alarm.id, result);
  }

  Future<void> _editAlarmTime(Alarm alarm) async {
    final initial = TimeOfDay(hour: alarm.hour, minute: alarm.minute);
    final picked = await _showDarkTimePicker(context, initial);
    if (picked != null && mounted) {
      _notifier.updateAlarmTime(alarm.id, picked.hour * 60 + picked.minute);
    }
  }

  Future<void> _pickSnoozeDuration(Duration current) async {
    final options = const [1, 5, 10, 15, 20, 30];
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => _DurationPickerDialog(
        title: 'Snooze for',
        options: options,
        currentMinutes: current.inMinutes,
      ),
    );
    if (v != null && mounted) _notifier.setSnoozeDuration(Duration(minutes: v));
  }

  Future<void> _pickRingDuration(Duration current) async {
    final options = const [15, 30, 60, 90, 120, 180, 300];
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => _DurationPickerDialog(
        title: 'Each alarm rings for',
        options: options,
        currentMinutes: current.inSeconds ~/ 60,
        labeller: (s) => s < 60 ? '${s}s' : '${s ~/ 60} min',
        rawValues: options,
        unit: 'seconds',
      ),
    );
    if (v != null && mounted) _notifier.setRingDuration(Duration(seconds: v));
  }

  Future<void> _openSoundPicker(String soundId) async {
    final result = await Navigator.of(context).push<String?>(
      MaterialPageRoute<String?>(
        builder: (_) => SoundPickerScreen(soundId: soundId),
      ),
    );
    if (result != null && mounted) {
      _notifier.setSoundId(result);
    }
  }

  // ─── Helpers ───────────────────────────────────────────────────────────────

  /// Opens a dark-themed [showTimePicker] dialog.
  ///
  /// Design interpretation: we wrap Flutter's M3 time picker in a [Theme]
  /// override so it stays grayscale-at-rest (accent = white, surface =
  /// tok.surface). This avoids a custom wheel while keeping the visual grammar.
  Future<TimeOfDay?> _showDarkTimePicker(
    BuildContext ctx,
    TimeOfDay initial,
  ) {
    return showTimePicker(
      context: ctx,
      initialTime: initial,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: tok.accent,
              onPrimary: tok.bgNight,
              surface: tok.surface,
              onSurface: tok.text,
              surfaceContainerHighest: tok.surface,
              onSurfaceVariant: tok.label,
            ),
            timePickerTheme: TimePickerThemeData(
              backgroundColor: tok.surface,
              dialBackgroundColor: tok.bgNight,
              dialHandColor: tok.accent,
              // Visible enough to find: it switches between dial and typing.
              entryModeIconColor: tok.text,
              // The picker defaults to textTheme.displayLarge — our 90 px ring
              // time — which overflows the hour/minute boxes (one digit shows).
              hourMinuteTextStyle: const TextStyle(
                fontFamily: 'ClashDisplay',
                fontWeight: FontWeight.w600,
                fontSize: 44,
                fontFeatures: tok.tabularFigures,
                height: 1.0,
              ),
              cancelButtonStyle: TextButton.styleFrom(
                foregroundColor: tok.label,
              ),
              confirmButtonStyle: TextButton.styleFrom(
                foregroundColor: tok.text,
              ),
            ),
          ),
          child: child!,
        );
      },
    );
  }

  Future<int?> _showIntDialog({
    required String label,
    required int initial,
    required int min,
    required int max,
  }) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _TextEntryDialog(
        title: label,
        initial: initial.toString(),
        numeric: true,
        accept: (v) {
          final n = int.tryParse(v);
          return n != null && n >= min && n <= max;
        },
      ),
    );
    return text == null ? null : int.tryParse(text);
  }

  static String _formatMinutes(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final asyncDraft = ref.watch(_provider);

    return asyncDraft.when(
      loading: () => _LoadingScaffold(groupId: widget.groupId),
      error: (e, _) => _ErrorScaffold(error: e),
      data: (draft) {
        // Seed name controller once on first load.
        if (!_nameInitialized) {
          _nameController.text = draft.name;
          _nameController.selection = TextSelection.collapsed(
            offset: draft.name.length,
          );
          _nameInitialized = true;
        }

        final canSave = ref.read(_provider.notifier).canSave;

        return Scaffold(
          backgroundColor: tok.bgNight,
          appBar: _buildAppBar(canSave),
          body: _buildBody(context, draft),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(bool canSave) {
    return AppBar(
      backgroundColor: tok.bgNight,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      leading: IconButton(
        icon: const Text(
          '‹',
          style: TextStyle(
            fontFamily: 'GeneralSans',
            fontSize: 22,
            color: tok.label,
            height: 1.0,
          ),
        ),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: TextField(
        controller: _nameController,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontFamily: 'ClashDisplay',
          fontWeight: FontWeight.w600,
          fontSize: 16,
          color: tok.text,
          height: 1.0,
        ),
        decoration: const InputDecoration(
          border: InputBorder.none,
          hintText: 'Name (optional)',
          hintStyle: TextStyle(
            fontFamily: 'ClashDisplay',
            fontWeight: FontWeight.w600,
            fontSize: 16,
            color: tok.dormant,
            height: 1.0,
          ),
          contentPadding: EdgeInsets.zero,
          isDense: true,
          isCollapsed: true,
        ),
        onChanged: _notifier.setName,
      ),
      actions: [
        GestureDetector(
          onTap: canSave ? _handleSave : null,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              'SAVE',
              style: tok.buttonStyle(size: 13).copyWith(
                color: canSave ? tok.text : tok.dormant,
                letterSpacing: 13 * tok.lsButton,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, AlarmGroup draft) {
    final reduced = MediaQuery.of(context).disableAnimations;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),

          // ── GENERATE ────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _buildGenerateSection(),
          ),

          const SizedBox(height: 24),
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const SizedBox(height: 24),

          // ── SEQUENCE ─────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _buildSequenceSection(draft, reduced),
          ),

          const SizedBox(height: 24),
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const SizedBox(height: 24),

          // ── REPEAT ───────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _buildRepeatSection(draft),
          ),

          const SizedBox(height: 24),
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const SizedBox(height: 24),

          // ── WHEN IT RINGS ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _buildWhenItRingsSection(draft),
          ),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  // ─── GENERATE section ─────────────────────────────────────────────────────

  Widget _buildGenerateSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Generate'),
        const SizedBox(height: 12),

        // Three fields in a row
        IntrinsicHeight(
          child: Row(
            children: [
              Expanded(
                child: GeneratorField(
                  label: 'Start',
                  value: _formatMinutes(_startMinutes),
                  onTap: _pickStartTime,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GeneratorField(
                  label: 'Every',
                  value: '$_intervalMinutes min',
                  onTap: _pickInterval,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GeneratorField(
                  label: 'Count',
                  value: '×$_count',
                  onTap: _pickCount,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // "Generate sequence" outline button
        GestureDetector(
          onTap: _generateSequence,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              border: Border.all(color: tok.border18, width: 1),
              borderRadius: BorderRadius.circular(tok.radius8),
            ),
            alignment: Alignment.center,
            child: Text(
              'Generate sequence',
              style: tok.buttonStyle(size: 13),
            ),
          ),
        ),
      ],
    );
  }

  // ─── SEQUENCE section ─────────────────────────────────────────────────────

  Widget _buildSequenceSection(AlarmGroup draft, bool reduced) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Sequence'),
        const SizedBox(height: 12),

        if (draft.alarms.isNotEmpty)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: draft.alarms.length,
            proxyDecorator: (child, _, _) => Material(
              color: tok.surface,
              borderRadius: BorderRadius.circular(tok.radius8),
              child: child,
            ),
            onReorderItem: (oldIndex, newIndex) {
              _notifier.reorderAlarms(oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final alarm = draft.alarms[index];
              return _AlarmRow(
                key: ValueKey(alarm.id),
                alarm: alarm,
                index: index,
                onTap: () => _editAlarmTime(alarm),
                onNameTap: () => _editAlarmLabel(alarm),
                onDelete: () => _notifier.removeAlarm(alarm.id),
              );
            },
          ),

        // "+ add alarm" ghost action
        GestureDetector(
          onTap: _addAlarm,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Text(
                  '+ add alarm',
                  style: tok.bodyStyle(size: 14, color: tok.dormant),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─── REPEAT section ───────────────────────────────────────────────────────

  Widget _buildRepeatSection(AlarmGroup draft) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Repeat'),
        const SizedBox(height: 12),
        DayPicker(
          selected: draft.repeatDays,
          onChanged: _notifier.setRepeatDays,
        ),
        const SizedBox(height: 6),
        Text(
          draft.repeatDays.isEmpty ? 'No days picked, so it rings once' : '',
          style: tok.captionStyle(),
        ),
      ],
    );
  }

  // ─── WHEN IT RINGS section ────────────────────────────────────────────────

  Widget _buildWhenItRingsSection(AlarmGroup draft) {
    final snoozeMinutes = draft.snoozeDuration.inMinutes;
    final ringSeconds = draft.ringDuration.inSeconds;
    final fadeSeconds = draft.volumeFadeIn.inSeconds.toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('When it rings'),
        const SizedBox(height: 16),

        // ── Stop by ──────────────────────────────────────────────────────
        Row(
          children: [
            Text('Stop by', style: tok.bodyStyle(size: 14, color: tok.text)),
            const SizedBox(width: 12),
            Expanded(
              child: WakeSegmentedControl<DismissMode>(
                items: const [DismissMode.tap, DismissMode.wakeProof],
                labels: const ['Tap', 'Wake-proof'],
                selected: draft.dismissMode,
                onChanged: _notifier.setDismissMode,
              ),
            ),
          ],
        ),

        // ── Wake-proof type (conditional) ─────────────────────────────
        if (draft.dismissMode == DismissMode.wakeProof) ...[
          const SizedBox(height: 8),
          WakeSegmentedControl<WakeProofType>(
            items: const [
              WakeProofType.math,
              WakeProofType.shake,
              WakeProofType.qr,
            ],
            labels: const ['Math', 'Shake', 'Scan'],
            selected: draft.wakeProofType ?? WakeProofType.math,
            onChanged: _setWakeProofType,
          ),
          if (_cameraRefused)
            GestureDetector(
              onTap: () => _setWakeProofType(WakeProofType.qr),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Scan needs the camera. Allow camera ›',
                  style: tok.captionStyle(color: tok.label),
                ),
              ),
            ),
        ],

        const SizedBox(height: 4),
        const Divider(color: tok.border06, height: 1, thickness: 1),

        // ── Snooze ──────────────────────────────────────────────────────
        _RingSettingsRow(
          label: 'Snooze',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (draft.snoozeEnabled)
                GestureDetector(
                  onTap: () => _pickSnoozeDuration(draft.snoozeDuration),
                  child: Text(
                    '$snoozeMinutes min',
                    style: tok.bodyStyle(size: 14, color: tok.label),
                  ),
                ),
              const SizedBox(width: 12),
              WakeToggle(
                value: draft.snoozeEnabled,
                onChanged: _notifier.setSnoozeEnabled,
                showLabels: false,
              ),
            ],
          ),
        ),

        const Divider(color: tok.border06, height: 1, thickness: 1),

        // ── Each rings ───────────────────────────────────────────────────
        _RingSettingsRow(
          label: 'Each rings',
          trailing: GestureDetector(
            onTap: () => _pickRingDuration(draft.ringDuration),
            child: Text(
              ringSeconds >= 60
                  ? '${ringSeconds ~/ 60} min'
                  : '${ringSeconds}s',
              style: tok.bodyStyle(size: 14, color: tok.label),
            ),
          ),
        ),

        const Divider(color: tok.border06, height: 1, thickness: 1),

        // ── Sound ────────────────────────────────────────────────────────
        _RingSettingsRow(
          label: 'Sound',
          trailing: GestureDetector(
            onTap: () => _openSoundPicker(draft.soundId),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${soundLabel(draft.soundId)} ›',
                  style: tok.bodyStyle(size: 14, color: tok.label),
                ),
              ],
            ),
          ),
        ),

        const Divider(color: tok.border06, height: 1, thickness: 1),

        // ── Fade in volume ───────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Fade in volume',
                    style: tok.bodyStyle(size: 14, color: tok.text),
                  ),
                  const Spacer(),
                  Text(
                    '${draft.volumeFadeIn.inSeconds}s',
                    style: tok.bodyStyle(size: 14, color: tok.label),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: tok.text,
                  inactiveTrackColor: tok.border12,
                  thumbColor: tok.accent,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 8),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: fadeSeconds.clamp(0, 60),
                  min: 0,
                  max: 60,
                  onChanged: (v) => _notifier
                      .setVolumeFadeIn(Duration(seconds: v.round())),
                ),
              ),
            ],
          ),
        ),

        const Divider(color: tok.border06, height: 1, thickness: 1),

        // ── Escalate ─────────────────────────────────────────────────────
        _RingSettingsRow(
          label: 'Louder each time',
          trailing: WakeToggle(
            value: draft.escalate,
            onChanged: _notifier.setEscalate,
            showLabels: false,
          ),
        ),
      ],
    );
  }
}

// ─── Alarm row ────────────────────────────────────────────────────────────────

/// A single reorderable, dismissible alarm time row in the SEQUENCE section.
class _AlarmRow extends StatelessWidget {
  const _AlarmRow({
    super.key,
    required this.alarm,
    required this.index,
    required this.onTap,
    required this.onNameTap,
    required this.onDelete,
  });

  final Alarm alarm;
  final int index;

  /// Edits the time.
  final VoidCallback onTap;

  /// Edits the alarm's name.
  final VoidCallback onNameTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey(alarm.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: tok.dormant.withValues(alpha: 0.15),
        child: Text(
          '×',
          style: tok.titleStyle(size: 18, color: tok.dormant),
        ),
      ),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 52,
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: tok.border06, width: 1),
            ),
          ),
          child: Row(
            children: [
              // Time in Clash Display 700, tabular figures
              Text(
                _formatTime(alarm.timeMinutes),
                style: const TextStyle(
                  fontFamily: 'ClashDisplay',
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  color: tok.text,
                  fontFeatures: tok.tabularFigures,
                  height: 1.0,
                ),
              ),
              // Name: tap to set or change it.
              Expanded(
                child: GestureDetector(
                  onTap: onNameTap,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    child: Text(
                      alarm.label ?? 'Add name',
                      key: ValueKey('alarm_name_${alarm.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tok.bodyStyle(
                        size: 14,
                        color: alarm.label == null ? tok.dormant : tok.label,
                      ),
                    ),
                  ),
                ),
              ),
              // Drag handle
              ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Text(
                    '⋮',
                    style: TextStyle(
                      fontFamily: 'GeneralSans',
                      fontSize: 18,
                      color: tok.dormant,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatTime(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

// ─── Settings row ─────────────────────────────────────────────────────────────

/// A labelled settings row with 48 px height and a trailing control.
class _RingSettingsRow extends StatelessWidget {
  const _RingSettingsRow({
    required this.label,
    required this.trailing,
  });

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Text(label, style: tok.bodyStyle(size: 14, color: tok.text)),
          const Spacer(),
          trailing,
        ],
      ),
    );
  }
}

// ─── Duration picker dialog ───────────────────────────────────────────────────

/// Simple option-list dialog for picking a duration.
class _DurationPickerDialog extends StatelessWidget {
  const _DurationPickerDialog({
    required this.title,
    required this.options,
    required this.currentMinutes,
    this.labeller,
    this.rawValues,
    this.unit = 'minutes',
  });

  final String title;

  /// The option values in whatever unit [unit] names.
  final List<int> options;

  /// The currently selected value in [unit].
  final int currentMinutes;

  /// Custom label builder; defaults to appending ' min'.
  final String Function(int)? labeller;

  /// Raw return values — if null, returns the option value as-is.
  final List<int>? rawValues;

  final String unit;

  @override
  Widget build(BuildContext context) {
    String defaultLabel(int v) => unit == 'seconds'
        ? (v < 60 ? '${v}s' : '${v ~/ 60} min')
        : '$v min';
    final lbl = labeller ?? defaultLabel;

    return SimpleDialog(
      backgroundColor: tok.surface,
      title: Text(title, style: tok.titleStyle()),
      children: [
        for (var i = 0; i < options.length; i++)
          SimpleDialogOption(
            onPressed: () =>
                Navigator.of(context).pop(rawValues?[i] ?? options[i]),
            child: Row(
              children: [
                Text(lbl(options[i]),
                    style: tok.bodyStyle(
                      size: 14,
                      color: options[i] == currentMinutes ? tok.text : tok.label,
                    )),
                if (options[i] == currentMinutes) ...[
                  const Spacer(),
                  const Text('✓',
                      style: TextStyle(color: tok.text, fontSize: 14)),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

// ─── Loading / error scaffolds ────────────────────────────────────────────────

class _LoadingScaffold extends StatelessWidget {
  const _LoadingScaffold({required this.groupId});

  final String? groupId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tok.bgNight,
      appBar: AppBar(
        backgroundColor: tok.bgNight,
        elevation: 0,
        leading: IconButton(
          icon: const Text(
            '‹',
            style: TextStyle(
              fontFamily: 'GeneralSans',
              fontSize: 22,
              color: tok.label,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          groupId == null ? 'New sequence' : 'Loading…',
          style: tok.titleStyle(size: 16),
        ),
        centerTitle: true,
      ),
      body: const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: tok.dormant,
          ),
        ),
      ),
    );
  }
}

class _ErrorScaffold extends StatelessWidget {
  const _ErrorScaffold({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tok.bgNight,
      appBar: AppBar(
        backgroundColor: tok.bgNight,
        elevation: 0,
        leading: IconButton(
          icon: const Text('‹',
              style: TextStyle(fontFamily: 'GeneralSans', fontSize: 22, color: tok.label)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Error', style: tok.titleStyle(size: 16, color: tok.dormant)),
        centerTitle: true,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error.toString(),
            style: tok.bodyStyle(),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

// ─── Text entry dialog ────────────────────────────────────────────────────────

/// A one-field dialog that owns its [TextEditingController], so the
/// controller is disposed only after the dialog's exit animation (disposing
/// it right after `showDialog` returns crashes the closing frame).
///
/// Pops with the entered text on OK or submit, when [accept] allows it; pops
/// with null on Cancel.
class _TextEntryDialog extends StatefulWidget {
  const _TextEntryDialog({
    required this.title,
    required this.initial,
    this.hint,
    this.maxLength,
    this.numeric = false,
    this.accept,
  });

  final String title;
  final String initial;
  final String? hint;
  final int? maxLength;
  final bool numeric;
  final bool Function(String value)? accept;

  @override
  State<_TextEntryDialog> createState() => _TextEntryDialogState();
}

class _TextEntryDialogState extends State<_TextEntryDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _ctrl.text;
    if (widget.accept?.call(value) ?? true) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: tok.surface,
      title: Text(widget.title, style: tok.titleStyle()),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLength: widget.maxLength,
        keyboardType: widget.numeric ? TextInputType.number : null,
        inputFormatters:
            widget.numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
        textCapitalization: widget.numeric
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        style: tok.bodyStyle(size: 15, color: tok.text),
        cursorColor: tok.accent,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: tok.bodyStyle(size: 15, color: tok.dormant),
          counterStyle: tok.captionStyle(),
          enabledBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: tok.border12),
            borderRadius: BorderRadius.circular(tok.radius8),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: tok.border16),
            borderRadius: BorderRadius.circular(tok.radius8),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel',
              style: tok.buttonStyle(size: 13, color: tok.label)),
        ),
        TextButton(
          onPressed: _submit,
          child: Text('OK', style: tok.buttonStyle(size: 13)),
        ),
      ],
    );
  }
}
