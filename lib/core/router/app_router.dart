import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/app_config/app_config_screen.dart';
import '../../features/branches/branches_screen.dart';
import '../../features/complaints/complaints_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/expenses/expenses_screen.dart';
import '../../features/fee_payments/fee_payments_screen.dart';
import '../../features/food_meals/food_meals_screen.dart';
import '../../features/navigation/app_shell.dart';
import '../../features/navigation/more_hub_screen.dart';
import '../../features/residents/residents_screen.dart';
import '../../features/rooms_beds/rooms_beds_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/staff/staff_screen.dart';
import '../../features/staff_attendance/staff_attendance_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) {
      if (state.matchedLocation == '/login') {
        return '/dashboard';
      }
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (_, __) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/residents',
                builder: (_, __) => const ResidentsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/beds',
                builder: (_, __) => const RoomsBedsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/payments',
                builder: (_, __) => const FeePaymentsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/more',
                builder: (_, __) => const MoreHubScreen(),
              ),
            ],
          ),
        ],
      ),
      // Full-screen routes for the remaining modules (all 12 modules covered)
      GoRoute(
        path: '/branches',
        builder: (_, __) => const BranchesScreen(),
      ),
      GoRoute(
        path: '/expenses',
        builder: (_, __) => const ExpensesScreen(),
      ),
      GoRoute(
        path: '/food-meals',
        builder: (_, __) => const FoodMealsScreen(),
      ),
      GoRoute(
        path: '/staff',
        builder: (_, __) => const StaffScreen(),
      ),
      GoRoute(
        path: '/staff-attendance',
        builder: (_, __) => const StaffAttendanceScreen(),
      ),
      GoRoute(
        path: '/complaints',
        builder: (_, __) => const ComplaintsScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, __) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/app-config',
        builder: (_, __) => const AppConfigScreen(),
      ),
    ],
  );
});
