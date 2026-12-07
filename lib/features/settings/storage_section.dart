/// The Storage group in Settings: what the phone keeps for offline use, when
/// it last caught up with the server, and the two things a person can do
/// about it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/offline_providers.dart';
import '../../app/providers.dart';
import '../../data/offline/sync_engine.dart';
import '../../demo/demo_mode.dart';
import '../../design/components/controls.dart';
import '../../design/components/offline_line.dart';
import '../../design/components/settings_list.dart';
import '../../design/components/sheet.dart';
import '../chat/relative_time.dart';

/// "512 B", "48 KB", "3.0 MB", "1.2 GB".
String formatBytes(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes < kb) return '$bytes B';
  if (bytes < mb) return '${(bytes / kb).round()} KB';
  if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / gb).toStringAsFixed(1)} GB';
}

class StorageSettingsSection extends ConsumerWidget {
  const StorageSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The demo keeps nothing: it has no server to catch up with.
    if (ref.watch(demoModeProvider)) return const SizedBox.shrink();
    final chats = ref.watch(savedChatsBytesProvider).value;
    final files = ref.watch(savedFilesBytesProvider).value;
    final cap = ref.watch(fileStoreProvider)?.capBytes;
    final now = ref.watch(clockProvider)();

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: IrisSettingsGroup(
        title: 'Storage',
        children: [
          IrisSettingsRow(
            label: 'Saved chats',
            value: chats == null ? '—' : formatBytes(chats),
          ),
          IrisSettingsRow(
            label: 'Saved files',
            value: files == null
                ? '—'
                : cap == null
                ? formatBytes(files)
                : '${formatBytes(files)} of ${cap ~/ (1024 * 1024)} MB',
          ),
          IrisSettingsRow(
            label: 'Last synced',
            value: _syncText(ref.watch(syncStatusProvider).value, now),
          ),
          NeedsServer(
            child: IrisSettingsRow(
              label: 'Sync now',
              onTap: () => unawaited(_syncNow(ref)),
            ),
          ),
          IrisSettingsRow(
            label: 'Clear saved files',
            sub: 'Pictures only. Chats stay on the phone.',
            onTap: () => unawaited(_clearFiles(context, ref)),
          ),
        ],
      ),
    );
  }

  static String _syncText(SyncProgress? status, DateTime now) {
    if (status == null) return 'Never';
    if (status.running) {
      return status.total == 0
          ? 'Syncing'
          : 'Syncing ${status.done} of ${status.total}';
    }
    final at = status.lastSynced;
    return at == null ? 'Never' : relativeTime(at, now);
  }

  static Future<void> _syncNow(WidgetRef ref) async {
    final engine = await ref.read(activeSyncProvider.future);
    await engine?.syncNow();
  }

  static Future<void> _clearFiles(BuildContext context, WidgetRef ref) async {
    final confirmed = await showIrisSheet<bool>(
      context: context,
      builder: (sheet) => IrisSheet(
        title: 'Clear saved files?',
        subtitle:
            'Pictures Iris saved on this phone are removed. They load again '
            'when you open them online. Chats are not touched.',
        actions: IrisSheetActions(
          secondary: IrisButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(sheet).pop(false),
          ),
          primary: IrisButton(
            label: 'Clear',
            tone: IrisButtonTone.danger,
            onPressed: () => Navigator.of(sheet).pop(true),
          ),
        ),
        child: const SizedBox.shrink(),
      ),
    );
    if (confirmed != true) return;
    await ref.read(fileStoreProvider)?.clear();
    ref.invalidate(savedFilesBytesProvider);
  }
}
