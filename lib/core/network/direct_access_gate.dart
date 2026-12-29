import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import 'supabase_providers.dart';

typedef DirectSessionFetcher = Future<String> Function(SupabaseClient client);

Future<String> fetchDirectOwnerRefreshToken(SupabaseClient client) async {
  final res = await client.functions.invoke(
    'direct-session',
    body: const <String, dynamic>{},
  );
  if (res.status < 200 || res.status >= 300) {
    final errMap = res.data is Map ? res.data as Map : null;
    final msg = errMap?['error']?.toString();
    throw Exception(msg ?? 'Unable to open direct session (${res.status}).');
  }
  final data = res.data;
  final token = data is Map ? data['refresh_token'] : null;
  if (token is! String || token.isEmpty) {
    throw Exception('Direct session response missing refresh_token.');
  }
  return token;
}

final directSessionFetcherProvider = Provider<DirectSessionFetcher>((ref) {
  return fetchDirectOwnerRefreshToken;
});

@immutable
class DirectAccessState {
  final bool ready;
  final bool loading;
  final String? errorMessage;

  const DirectAccessState({
    this.ready = false,
    this.loading = false,
    this.errorMessage,
  });
}

final directAccessProvider =
    StateNotifierProvider<DirectAccessController, DirectAccessState>((ref) {
  return DirectAccessController(
    client: ref.watch(supabaseClientProvider),
    fetcher: ref.watch(directSessionFetcherProvider),
    onSessionReady: () => ref.invalidate(currentOwnerProvider),
  );
});

class DirectAccessController extends StateNotifier<DirectAccessState> {
  final SupabaseClient client;
  final DirectSessionFetcher fetcher;
  final VoidCallback onSessionReady;

  DirectAccessController({
    required this.client,
    required this.fetcher,
    required this.onSessionReady,
  }) : super(DirectAccessState(ready: client.auth.currentSession != null));

  Future<void> ensureDirectSession() async {
    if (state.ready || client.auth.currentSession != null) {
      if (!state.ready) {
        state = const DirectAccessState(ready: true, loading: false);
      }
      return;
    }
    if (state.loading) return;

    state = const DirectAccessState(ready: false, loading: true);
    try {
      final refreshToken = await fetcher(client);
      await client.auth.setSession(refreshToken);
      onSessionReady();
      if (!mounted) return;
      state = const DirectAccessState(ready: true, loading: false);
    } catch (e) {
      if (!mounted) return;
      state = DirectAccessState(
        ready: false,
        loading: false,
        errorMessage: friendlyErrorMessage(e),
      );
    }
  }
}

/// Ensures an active backend session without showing any Login or Sign Up UI
/// so the application opens directly to the PG management dashboard.
class DirectAccessGate extends ConsumerStatefulWidget {
  final Widget child;

  const DirectAccessGate({
    super.key,
    required this.child,
  });

  @override
  ConsumerState<DirectAccessGate> createState() => _DirectAccessGateState();
}

class _DirectAccessGateState extends ConsumerState<DirectAccessGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(directAccessProvider.notifier).ensureDirectSession();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final accessState = ref.watch(directAccessProvider);
    if (accessState.ready) {
      return widget.child;
    }

    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/images/app_logo.png',
                        width: 68,
                        height: 68,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.apartment_rounded,
                          size: 48,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        ExcelConstants.appTitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 16),
                      if (accessState.errorMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.dangerColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            accessState.errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.error),
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => ref
                              .read(directAccessProvider.notifier)
                              .ensureDirectSession(),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                        ),
                      ] else ...[
                        const CircularProgressIndicator(),
                        const SizedBox(height: 14),
                        Text(
                          'Opening Shree Ram Home PG...',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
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
