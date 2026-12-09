import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import 'app_update_models.dart';
import 'app_update_provider.dart';

/// Wraps the application root to check remote version configuration on startup,
/// enforce mandatory updates, and present optional updates cleanly.
class AppUpdateGate extends ConsumerStatefulWidget {
  final Widget child;
  final bool autoCheckOnInit;

  const AppUpdateGate({
    super.key,
    required this.child,
    this.autoCheckOnInit = true,
  });

  @override
  ConsumerState<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends ConsumerState<AppUpdateGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoCheckOnInit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(appUpdateProvider.notifier).checkOnStartup();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appUpdateProvider.notifier).onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final updateState = ref.watch(appUpdateProvider);
    final config = updateState.config;

    if (updateState.availability == UpdateAvailability.mandatory &&
        config != null) {
      return PopScope(
        canPop: false,
        child: Stack(
          children: [
            ExcludeSemantics(
              child: IgnorePointer(child: widget.child),
            ),
            Positioned.fill(
              child: MandatoryUpdateScreen(
                state: updateState,
                config: config,
                onUpdateNow: () =>
                    ref.read(appUpdateProvider.notifier).startUpdate(),
                onOpenPermissionSettings: () => ref
                    .read(appUpdateProvider.notifier)
                    .openInstallPermissionSettings(),
              ),
            ),
          ],
        ),
      );
    }

    if (updateState.showOptionalPrompt && config != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || updateState.isBusy) return;
          ref.read(appUpdateProvider.notifier).dismissOptional();
        },
        child: Stack(
          children: [
            widget.child,
            const Positioned.fill(
              child: ModalBarrier(
                dismissible: false,
                color: Colors.black54,
              ),
            ),
            Positioned.fill(
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: OptionalUpdateDialog(
                      state: updateState,
                      config: config,
                      onUpdateNow: () =>
                          ref.read(appUpdateProvider.notifier).startUpdate(),
                      onLater: () => ref
                          .read(appUpdateProvider.notifier)
                          .dismissOptional(),
                      onOpenPermissionSettings: () => ref
                          .read(appUpdateProvider.notifier)
                          .openInstallPermissionSettings(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (updateState.isSavingDismissal) {
      return PopScope(
        canPop: false,
        child: widget.child,
      );
    }

    return widget.child;
  }
}

class MandatoryUpdateScreen extends StatelessWidget {
  final AppUpdateState state;
  final AppVersionConfig config;
  final VoidCallback onUpdateNow;
  final VoidCallback onOpenPermissionSettings;

  const MandatoryUpdateScreen({
    super.key,
    required this.state,
    required this.config,
    required this.onUpdateNow,
    required this.onOpenPermissionSettings,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final installedLabel = state.installed?.toString() ?? 'Installed';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 72,
                          height: 72,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Image.asset(
                            'assets/images/app_logo.png',
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.system_update_rounded,
                              size: 40,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Shree Ram Home PG',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: cs.primary,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        config.updateTitle.isNotEmpty
                            ? config.updateTitle
                            : 'Important Update Required',
                        textAlign: TextAlign.center,
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _VersionRow(
                              label: 'Current Version',
                              value: installedLabel,
                            ),
                            const SizedBox(height: 4),
                            _VersionRow(
                              label: 'Minimum Required',
                              value:
                                  '${config.minimumRequiredVersion} (${config.minimumRequiredVersionCode})',
                            ),
                            const SizedBox(height: 4),
                            _VersionRow(
                              label: 'Latest Available',
                              value:
                                  '${config.latestVersion} (${config.latestVersionCode})',
                              highlight: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        config.updateMessage,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 18),
                      _DownloadProgressSection(state: state),
                      if (state.downloadPhase ==
                          UpdateDownloadPhase.permissionRequired) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: onOpenPermissionSettings,
                          icon: const Icon(Icons.admin_panel_settings_outlined),
                          label: const Text('Open Install Permission Settings'),
                        ),
                      ],
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: state.isBusy ? null : onUpdateNow,
                        icon: Icon(
                          state.downloadPhase == UpdateDownloadPhase.failed
                              ? Icons.refresh_rounded
                              : Icons.download_rounded,
                        ),
                        label: Text(
                          state.isBusy
                              ? 'Updating...'
                              : state.downloadPhase == UpdateDownloadPhase.failed
                                  ? 'Retry Download'
                                  : 'Update Now',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Android will ask you to confirm updating the existing Shree Ram Home PG app. Your PG data and owner account remain preserved.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OptionalUpdateDialog extends StatelessWidget {
  final AppUpdateState state;
  final AppVersionConfig config;
  final VoidCallback onUpdateNow;
  final VoidCallback onLater;
  final VoidCallback onOpenPermissionSettings;

  const OptionalUpdateDialog({
    super.key,
    required this.state,
    required this.config,
    required this.onUpdateNow,
    required this.onLater,
    required this.onOpenPermissionSettings,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final installedLabel = state.installed?.toString() ?? 'Installed';

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: AlertDialog(
        icon: Icon(Icons.system_update_alt_rounded, color: cs.primary, size: 34),
        title: Text(
          config.updateTitle.isNotEmpty
              ? config.updateTitle
              : 'New Update Available',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(config.updateMessage),
            const SizedBox(height: 12),
            Text(
              'Installed: $installedLabel  ->  Latest: ${config.latestVersion} (${config.latestVersionCode})',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
            ),
            const SizedBox(height: 12),
            _DownloadProgressSection(state: state),
            if (state.downloadPhase ==
                UpdateDownloadPhase.permissionRequired) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onOpenPermissionSettings,
                icon: const Icon(Icons.settings_outlined, size: 18),
                label: const Text('Allow Install Permission'),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Android will ask for confirmation before updating in place.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        actions: [
          if (!state.isBusy)
            TextButton(
              onPressed: onLater,
              child: const Text('Later'),
            ),
          FilledButton(
            onPressed: state.isBusy ? null : onUpdateNow,
            child: Text(
              state.isBusy
                  ? 'Downloading...'
                  : state.downloadPhase == UpdateDownloadPhase.failed
                      ? 'Retry'
                      : 'Update Now',
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadProgressSection extends StatelessWidget {
  final AppUpdateState state;

  const _DownloadProgressSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final phase = state.downloadPhase;

    if (phase == UpdateDownloadPhase.idle &&
        state.errorMessage == null &&
        state.statusMessage == null) {
      return const SizedBox.shrink();
    }

    final pct = state.downloadProgress != null
        ? '${(state.downloadProgress! * 100).clamp(0, 100).toStringAsFixed(0)}%'
        : null;

    final receivedMb =
        (state.receivedBytes / (1024 * 1024)).toStringAsFixed(1);
    final totalMb = state.totalBytes != null
        ? (state.totalBytes! / (1024 * 1024)).toStringAsFixed(1)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phase == UpdateDownloadPhase.downloading ||
            phase == UpdateDownloadPhase.validating) ...[
          LinearProgressIndicator(
            value: phase == UpdateDownloadPhase.validating
                ? null
                : state.downloadProgress,
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  phase == UpdateDownloadPhase.validating
                      ? 'Verifying APK signature...'
                      : 'Downloading update...',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Text(
                pct != null
                    ? (totalMb != null
                        ? '$pct ($receivedMb / $totalMb MB)'
                        : pct)
                    : '$receivedMb MB',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ],
        if (state.statusMessage != null &&
            phase != UpdateDownloadPhase.downloading &&
            phase != UpdateDownloadPhase.validating) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              state.statusMessage!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
        if (state.errorMessage != null && phase == UpdateDownloadPhase.failed) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.dangerColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppTheme.dangerColor.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              state.errorMessage!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.dangerColor,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ],
    );
  }
}

class _VersionRow extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _VersionRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: highlight ? cs.primary : cs.onSurface,
              ),
        ),
      ],
    );
  }
}
