import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/active_call/screens/active_call_screen.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/auth/screens/auth_screen.dart';
import 'package:allo/features/auth/screens/splash_screen.dart';
import 'package:allo/features/call_history/screens/call_history_screen.dart';
import 'package:allo/features/chats/screens/chats_screen.dart';
import 'package:allo/features/chats/screens/new_chat_screen.dart';
import 'package:allo/features/contacts/screens/contacts_screen.dart';
import 'package:allo/features/conversation/screens/conversation_screen.dart';
import 'package:allo/features/home/screens/home_screen.dart';
import 'package:allo/features/incoming_call/screens/incoming_call_screen.dart';
import 'package:allo/features/navigation/screens/main_shell.dart';
import 'package:allo/features/navigation/widgets/animated_branches.dart';
import 'package:allo/features/onboarding/screens/onboarding_screen.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/features/settings/screens/settings_screen.dart';

/// Toutes les routes d'Allo, à UN seul endroit (un seul routeur dans l'app).
abstract final class AlloRoutes {
  /// Écran d'attente : le routeur en redirige dès que la session et le profil
  /// sont connus.
  static const String root = '/';
  static const String auth = '/auth';

  // Onglets (dans la coque de navigation).
  static const String chats = '/chats';
  static const String contacts = '/contacts';
  static const String history = '/history';
  static const String settings = '/settings';

  // Écrans plein écran du module Social & Chat.
  static const String newChat = '/new-chat';
  static const String conversation = '/conversation/:conversationId';
  static String conversationPath(String id) =>
      '/conversation/${Uri.encodeComponent(id)}';

  // Module Voix & Appels (Membre 5).
  static const String onboarding = '/onboarding';
  static const String incoming = '/incoming';
  static const String call = '/call';

  /// Accueil de démonstration du module vocal (simuler un appel entrant).
  static const String demoCalls = '/demo';

  /// « Retour à l'application » : destination utilisée par le module vocal
  /// à la fin d'un appel ou d'un parcours.
  static const String home = chats;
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

/// Page qui glisse légèrement depuis la droite (conversation, nouvelle
/// discussion) ; instantanée si la réduction des animations est active.
Page<void> _slidePage(BuildContext context, GoRouterState state, Widget child) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: reduced ? Duration.zero : AlloMotion.slow,
    reverseTransitionDuration: reduced ? Duration.zero : AlloMotion.base,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reduced) return child;
      final curved = animation.drive(CurveTween(curve: AlloMotion.emphasized));
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: curved.drive(
            Tween<Offset>(begin: const Offset(0.06, 0), end: Offset.zero),
          ),
          child: child,
        ),
      );
    },
  );
}

class _RouterRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Décide où l'utilisateur doit être, d'après la session et le profil :
///  * sans session : écran d'authentification ;
///  * session ouverte, profil pas encore chargé : écran d'attente ;
///  * profil chargé : si le parcours vocal partagé est requis, redirection
///    contrôlée vers lui (une fois terminé, le profil ne le requiert plus) ;
///    sinon, les conversations.
String? _redirect(Ref ref, GoRouterState state) {
  final path = state.uri.path;
  final auth = ref.read(authSessionProvider);
  if (auth is! AuthSignedIn) {
    return path == AlloRoutes.auth ? null : AlloRoutes.auth;
  }
  final profile = ref.read(profileProvider).profile;
  final value = profile.data;
  if (value == null) {
    return path == AlloRoutes.root ? null : AlloRoutes.root;
  }
  final inVoiceModule = path == AlloRoutes.onboarding ||
      path == AlloRoutes.incoming ||
      path == AlloRoutes.call;
  if (value.voiceOnboardingRequired && !inVoiceModule) {
    return AlloRoutes.onboarding;
  }
  if (path == AlloRoutes.auth || path == AlloRoutes.root) {
    return AlloRoutes.chats;
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'allo-root');
  final refresh = _RouterRefresh();
  ref.listen<AuthSessionState>(authSessionProvider, (_, __) => refresh.ping());
  ref.listen<ProfileState>(profileProvider, (_, __) => refresh.ping());

  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: AlloRoutes.root,
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(ref, state),
    routes: [
      GoRoute(
        path: AlloRoutes.root,
        pageBuilder: (context, state) =>
            _page(context, state, const SplashScreen()),
      ),
      GoRoute(
        path: AlloRoutes.auth,
        pageBuilder: (context, state) =>
            _page(context, state, const AuthScreen()),
      ),
      StatefulShellRoute(
        builder: (context, state, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            AnimatedBranchContainer(
          currentIndex: navigationShell.currentIndex,
          children: children,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AlloRoutes.chats,
                pageBuilder: (context, state) =>
                    const NoTransitionPage<void>(child: ChatsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AlloRoutes.contacts,
                pageBuilder: (context, state) =>
                    const NoTransitionPage<void>(child: ContactsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AlloRoutes.history,
                pageBuilder: (context, state) =>
                    const NoTransitionPage<void>(child: CallHistoryScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AlloRoutes.settings,
                pageBuilder: (context, state) =>
                    const NoTransitionPage<void>(child: SettingsScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AlloRoutes.newChat,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            _slidePage(context, state, const NewChatScreen()),
      ),
      GoRoute(
        path: AlloRoutes.conversation,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => _slidePage(
          context,
          state,
          ConversationScreen(
            conversationId: state.pathParameters['conversationId']!,
          ),
        ),
      ),
      GoRoute(
        path: AlloRoutes.onboarding,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            _page(context, state, const OnboardingScreen()),
      ),
      GoRoute(
        path: AlloRoutes.incoming,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            _page(context, state, const IncomingCallScreen()),
      ),
      GoRoute(
        path: AlloRoutes.call,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            _page(context, state, const ActiveCallScreen()),
      ),
      GoRoute(
        path: AlloRoutes.demoCalls,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            _slidePage(context, state, const HomeScreen()),
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});
