/// Placeholder editor screen — full implementation is the next task.
///
/// Accepts an optional [groupId]: null means "create new sequence", non-null
/// means "edit existing". The real editor (GENERATE / SEQUENCE / REPEAT /
/// WHEN IT RINGS sections) lands in the following task.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/theme/tokens.dart' as tok;

class EditorScreen extends ConsumerWidget {
  const EditorScreen({super.key, this.groupId});

  /// The id of the group to edit, or null to create a new sequence.
  final String? groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(groupListProvider);
    final isNew = groupId == null;

    final title = isNew
        ? 'New sequence'
        : groupsAsync.when(
            data: (groups) {
              final match = groups.where((g) => g.id == groupId);
              return match.isNotEmpty ? match.first.name : 'Sequence';
            },
            loading: () => 'Sequence',
            error: (_, _) => 'Sequence',
          );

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
              color: tok.text,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          title,
          style: tok.titleStyle(size: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'SAVE',
              style: tok.buttonStyle(size: 13).copyWith(
                    letterSpacing: 13 * tok.lsButton,
                    color: tok.text,
                  ),
            ),
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isNew ? 'Build your first wake sequence' : title,
              style: tok.heading(),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'Editor — coming soon',
              style: tok.bodyStyle(),
            ),
          ],
        ),
      ),
    );
  }
}
