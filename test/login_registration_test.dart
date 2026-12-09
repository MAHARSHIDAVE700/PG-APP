import 'package:central_pg_management/core/network/supabase_providers.dart';
import 'package:central_pg_management/features/auth/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('Owner Sign Up shows all 5 required fields and validates inputs',
      (tester) async {
    final mockClient = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test_key',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(mockClient),
        ],
        child: const MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );

    expect(find.text('Shree Ram Home PG'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Owner Sign Up'), findsOneWidget);

    await tester.tap(find.text('Owner Sign Up'));
    await tester.pumpAndSettle();

    expect(find.text('Full Name'), findsOneWidget);
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Confirm Password'), findsOneWidget);
    expect(find.text('Owner Verification Code'), findsOneWidget);

    // Submit empty form -> required field validations block registration
    await tester.ensureVisible(find.text('Verify Code & Register'));
    await tester.tap(find.text('Verify Code & Register'));
    await tester.pumpAndSettle();

    expect(find.text('Full Name is required'), findsOneWidget);
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    expect(find.text('Owner Verification Code is required'), findsOneWidget);
  });
}
