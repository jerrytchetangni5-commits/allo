import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/config/app_config.dart';
import 'package:allo/core/config/allo_config.dart';
import 'package:allo/features/auth/auth_gate.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/active_call/screens/active_call_screen.dart';
import 'package:allo/features/home/home_screen.dart';
import 'package:allo/features/incoming_call/screens/incoming_call_screen.dart';
import 'package:allo/features/onboarding/screens/onboarding_screen.dart';

abstract final class AlloRoutes {
  static const String home = '/';
  static const String onboarding = '/onboarding';
  static const String incoming = '/incoming';
  static const String call = '/call';
  static const String auth = '/auth';
}

/// Page à fondu léger ; instantanée si la réduction des animations est active.
Page<void> _page(BuildContext context, GoRouterState state, Widget child) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: reduced ? Duration.zero : AlloMotion.slow,
    reverseTransitionDuration: reduced ? Duration.zero : AlloMotion.base,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reduced) return child;
      return FadeTransition(
        opacity: animation.drive(CurveTween(curve: AlloMotion.emphasized)),
        child: ScaleTransition(
          scale: animation.drive(
            Tween<double>(begin: 0.985, end: 1)
                .chain(CurveTween(curve: AlloMotion.emphasized)),
          ),
          child: child,
        ),
      );
    },
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    // Si Supabase est configuré, on passe d'abord par l'authentification ;
    // sinon l'application démarre directement sur l'accueil de démonstration.
    initialLocation: AppConfig.hasSupabaseConfig
        ? AlloRoutes.auth
        : (AlloConfig.skipOnboarding ? AlloRoutes.home : AlloRoutes.onboarding),
    routes: [
      GoRoute(
        path: AlloRoutes.auth,
        pageBuilder: (context, state) => _page(context, state, const AuthGate()),
      ),
      GoRoute(
        path: AlloRoutes.home,
        pageBuilder: (context, state) =>
            _page(context, state, const HomeScreen()),
      ),
      GoRoute(
        path: AlloRoutes.onboarding,
        pageBuilder: (context, state) =>
            _page(context, state, const OnboardingScreen()),
      ),
      GoRoute(
        path: AlloRoutes.incoming,
        pageBuilder: (context, state) =>
            _page(context, state, const IncomingCallScreen()),
      ),
      GoRoute(
        path: AlloRoutes.call,
        pageBuilder: (context, state) =>
            _page(context, state, const ActiveCallScreen()),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
