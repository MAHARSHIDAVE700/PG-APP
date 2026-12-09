import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _inviteCodeController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _loading = false;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _inviteCodeController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });

    if (_isSignUp) {
      await _signUpWithManagementCode();
    } else {
      await _signIn();
    }
  }

  Future<void> _signIn() async {
    try {
      final client = ref.read(supabaseClientProvider);
      final response = await client.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      final user = response.user;
      if (user == null) {
        throw Exception('Authentication failed. Please try again.');
      }

      final ownerRow = await client
          .from('owners')
          .select()
          .eq('id', user.id)
          .maybeSingle();

      if (ownerRow == null || ownerRow['is_active'] != true) {
        await client.auth.signOut();
        throw Exception(
          'This account is not an active authorized PG owner.',
        );
      }

      ref.invalidate(currentOwnerProvider);
    } on AuthException catch (e) {
      setState(() => _errorText = e.message);
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _signUpWithManagementCode() async {
    try {
      final client = ref.read(supabaseClientProvider);
      final inviteCode = _inviteCodeController.text.trim().toUpperCase();
      final fullName = _nameController.text.trim();
      final phone = _phoneController.text.trim();
      final email = _emailController.text.trim().toLowerCase();
      final password = _passwordController.text;

      // Step 1: Verify management invite code on server BEFORE calling auth.signUp
      final isValidCode = await client.rpc(
        'rpc_verify_owner_invite_code',
        params: {'p_invite_code': inviteCode},
      );
      if (isValidCode != true) {
        throw Exception(
          'Invalid or already-used management verification code (or all 3 owner slots are full).',
        );
      }

      // Step 2: Create Supabase Auth user
      final authRes = await client.auth.signUp(
        email: email,
        password: password,
        data: {'full_name': fullName},
      );
      final user = authRes.user;
      if (user == null) {
        throw Exception('Sign up failed. Please try again.');
      }

      // Step 3: Atomically claim invite code & register owner profile
      await client.rpc(
        'rpc_claim_owner_invite',
        params: {
          'p_invite_code': inviteCode,
          'p_user_id': user.id,
          'p_full_name': fullName,
          'p_email': email,
          'p_phone': phone.isEmpty ? null : phone,
        },
      );

      if (authRes.session != null) {
        ref.invalidate(currentOwnerProvider);
      } else {
        setState(() {
          _isSignUp = false;
          _passwordController.clear();
          _confirmPasswordController.clear();
          _infoText =
              'Owner account verified & created! Check your email to confirm, then Sign In.';
        });
      }
    } on AuthException catch (e) {
      setState(() => _errorText = e.message);
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: [
                        ClipOval(
                          child: Image.asset(
                            'assets/images/app_logo.png',
                            width: 92,
                            height: 92,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Shree Ram Home PG',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Authorized 3-Owner Operations Portal',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (!AppEnv.isConfigured)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.warningColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.warningColor),
                      ),
                      child: const Text(
                        'Supabase environment keys missing. Launch with --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_ANON_KEY=...',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(
                                  value: false,
                                  icon: Icon(Icons.login_rounded, size: 18),
                                  label: Text('Sign In'),
                                ),
                                ButtonSegment(
                                  value: true,
                                  icon: Icon(Icons.verified_user_outlined,
                                      size: 18),
                                  label: Text('Owner Sign Up'),
                                ),
                              ],
                              selected: {_isSignUp},
                              onSelectionChanged: _loading
                                  ? null
                                  : (sel) {
                                      setState(() {
                                        _isSignUp = sel.first;
                                        _errorText = null;
                                        _infoText = null;
                                      });
                                    },
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _isSignUp
                                  ? 'Management Owner Registration'
                                  : 'Owner Sign In',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _isSignUp
                                  ? 'Requires a unique one-time Management Verification Code (max 3 owners).'
                                  : 'Sign in with your authorized PG owner email and password.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (_isSignUp) ...[
                              TextFormField(
                                controller: _inviteCodeController,
                                textCapitalization:
                                    TextCapitalization.characters,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Management Verification Code',
                                  hintText: 'e.g. PGM-XXXX-XXXX',
                                  prefixIcon: Icon(Icons.vpn_key_outlined),
                                ),
                                validator: (v) => AppValidators.requiredField(
                                    v, 'Management Verification Code'),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _nameController,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Owner Full Name',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (v) =>
                                    AppValidators.requiredField(v, 'Full Name'),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Mobile Number (Optional)',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return null;
                                  }
                                  return AppValidators.mobileNumber(v);
                                },
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Owner Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (v) {
                                final req =
                                    AppValidators.requiredField(v, 'Email');
                                if (req != null) return req;
                                if (!v!.contains('@')) {
                                  return 'Enter a valid email address';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: _isSignUp
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              onFieldSubmitted:
                                  _isSignUp ? null : (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(_obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined),
                                  onPressed: () => setState(() =>
                                      _obscurePassword = !_obscurePassword),
                                ),
                              ),
                              validator: (v) {
                                final req =
                                    AppValidators.requiredField(v, 'Password');
                                if (req != null) return req;
                                if (_isSignUp && v!.length < 8) {
                                  return 'Password must be at least 8 characters';
                                }
                                return null;
                              },
                            ),
                            if (_isSignUp) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _confirmPasswordController,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _submit(),
                                decoration: const InputDecoration(
                                  labelText: 'Confirm Password',
                                  prefixIcon: Icon(Icons.lock_reset_outlined),
                                ),
                                validator: (v) {
                                  if (v != _passwordController.text) {
                                    return 'Passwords do not match';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            if (_infoText != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.successColor
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _infoText!,
                                  style: const TextStyle(
                                    color: AppTheme.successColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            if (_errorText != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.dangerColor
                                      .withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _errorText!,
                                  style: const TextStyle(
                                    color: AppTheme.dangerColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: _loading ? null : _submit,
                              icon: _loading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(_isSignUp
                                      ? Icons.verified_user_rounded
                                      : Icons.login_rounded),
                              label: Text(_loading
                                  ? (_isSignUp
                                      ? 'Verifying & Creating...'
                                      : 'Signing in...')
                                  : (_isSignUp
                                      ? 'Verify Code & Create Account'
                                      : 'Sign In to Dashboard')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
