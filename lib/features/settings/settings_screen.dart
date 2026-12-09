import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/update/app_update_models.dart';
import '../../core/update/app_update_provider.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final idSequencesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final data = await ref
      .watch(supabaseClientProvider)
      .from('id_sequences')
      .select()
      .order('prefix');
  return List<Map<String, dynamic>>.from(data);
});

final activityLogsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final data = await ref
      .watch(supabaseClientProvider)
      .from('activity_logs')
      .select()
      .order('created_at', ascending: false)
      .limit(50);
  return List<Map<String, dynamic>>.from(data);
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerAsync = ref.watch(currentOwnerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);
    final updateState = ref.watch(appUpdateProvider);
    final installedVersion =
        updateState.installed ?? ref.watch(installedAppVersionProvider).valueOrNull;
    final branchesAsync = ref.watch(branchesListProvider);
    final seqAsync = ref.watch(idSequencesProvider);
    final logsAsync = ref.watch(activityLogsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
            BilingualLabels.titleWithGu('Settings', 'settings', showGu)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Owner Profile Card
          ownerAsync.when(
            data: (owner) => Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor:
                              Theme.of(context).colorScheme.primary,
                          foregroundColor:
                              Theme.of(context).colorScheme.onPrimary,
                          child: Text(
                            (owner?.fullName ?? 'O')[0].toUpperCase(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                owner?.fullName ?? 'Authorized Owner',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                              Text(owner?.email ?? ''),
                            ],
                          ),
                        ),
                        const StatusBadge(label: 'Owner'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _changePasswordDialog(context, ref),
                          icon: const Icon(Icons.lock_reset_rounded, size: 18),
                          label: const Text('Change Password'),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.dangerColor,
                          ),
                          onPressed: () async {
                            await ref
                                .read(supabaseClientProvider)
                                .auth
                                .signOut();
                            ref.invalidate(currentOwnerProvider);
                          },
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: const Text('Sign Out'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 14),

          // Appearance & Language
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Theme Mode'),
                  subtitle: Text(themeMode.name.toUpperCase()),
                  trailing: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('Auto')),
                      ButtonSegment(
                          value: ThemeMode.light, label: Text('Light')),
                      ButtonSegment(
                          value: ThemeMode.dark, label: Text('Dark')),
                    ],
                    selected: {themeMode},
                    onSelectionChanged: (sel) => ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(sel.first),
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.translate_rounded),
                  title: const Text('Show Gujarati Labels'),
                  subtitle: const Text(
                      'Display original Gujarati sheet titles from Excel'),
                  value: showGu,
                  onChanged: (v) =>
                      ref.read(gujaratiLabelsProvider.notifier).toggle(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // App Version & Updates
          Card(
            child: ListTile(
              leading: const Icon(Icons.system_update_rounded),
              title: const Text('App Version & Updates'),
              subtitle: Text(
                installedVersion != null
                    ? 'Installed: v${installedVersion.versionName} (Build ${installedVersion.versionCode})'
                    : 'Loading installed app version...',
              ),
              trailing: FilledButton.tonalIcon(
                onPressed: updateState.checking
                    ? null
                    : () async {
                        final outcome = await ref
                            .read(appUpdateProvider.notifier)
                            .checkManually();
                        if (!context.mounted) return;
                        if (outcome.errorMessage != null &&
                            outcome.availability == UpdateAvailability.upToDate) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(outcome.errorMessage!)),
                          );
                        } else if (outcome.availability ==
                            UpdateAvailability.upToDate) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'App is up to date (v${outcome.installed.versionName}, Build ${outcome.installed.versionCode}).',
                              ),
                            ),
                          );
                        }
                      },
                icon: updateState.checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Check Updates'),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Sheet 11: PGનાં નામ & મહત્વપૂર્ણ ID Formats
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Master Branch Names (PGનાં નામ)',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextButton(
                        onPressed: () => context.push('/branches'),
                        child: const Text('Manage'),
                      ),
                    ],
                  ),
                  branchesAsync.when(
                    data: (bs) => Column(
                      children: bs
                          .map((b) => ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Text(
                                  (b['branch_code'] as String?) ?? '',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                                title: Text((b['name'] as String?) ?? ''),
                                trailing: Text('${b['bed_capacity']} beds'),
                              ))
                          .toList(),
                    ),
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Text(e.toString()),
                  ),
                  const Divider(height: 18),
                  const Text(
                    'Important ID Sequences (મહત્વપૂર્ણ ID)',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  seqAsync.when(
                    data: (seqs) => Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: seqs
                          .map((s) => Chip(
                                label: Text(
                                  '${s['prefix']}: next #${(s['last_value'] as num).toInt() + 1} (pad ${s['padding']})',
                                ),
                              ))
                          .toList(),
                    ),
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Text(e.toString()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Multi-Owner Activity Audit Log
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Recent Activity Logs (All 3 Owners)',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        onPressed: () => ref.invalidate(activityLogsProvider),
                      ),
                    ],
                  ),
                  logsAsync.when(
                    data: (logs) {
                      if (logs.isEmpty) {
                        return const Text('No activity logged yet.');
                      }
                      return Column(
                        children: logs.take(20).map((l) {
                          final dt = AppFormatters.parseDate(l['created_at']);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: StatusBadge(
                              label: (l['action'] as String?) ?? '',
                              customColor: l['action'] == 'INSERT'
                                  ? AppTheme.successColor
                                  : AppTheme.infoColor,
                            ),
                            title: Text(
                              '${l['table_name']} ${l['record_code'] ?? ''}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              'By ${l['actor_name']} · ${AppFormatters.dateTime(dt)}',
                            ),
                          );
                        }).toList(),
                      );
                    },
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Text(e.toString()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changePasswordDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final passCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Password'),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New Password (min 8 chars)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final pwd = passCtrl.text.trim();
              if (pwd.length < 8) return;
              try {
                await ref
                    .read(supabaseClientProvider)
                    .auth
                    .updateUser(UserAttributes(password: pwd));
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Password updated.')),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(friendlyErrorMessage(e))),
                  );
                }
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }
}
