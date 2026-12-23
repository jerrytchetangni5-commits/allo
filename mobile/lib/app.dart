import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/router/call_coordinator.dart';
import 'package:allo/core/services/network_calls_session.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/data/demo/demo_call_log_recorder.dart';

class AlloApp extends ConsumerWidget {
  const AlloApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Maintient le coordinateur en vie : notifications → appel → navigation.
    ref.watch(callCoordinatorProvider);
    // Présence et sonnerie disponibles dans tout l'écran Contacts ou non.
    ref.watch(networkCallsSessionProvider);
    // Démonstration : alimente le journal d'appels fictif (sans effet en réel).
    ref.watch(demoCallLogRecorderProvider);

    return MaterialApp.router(
      title: 'Allo',
      debugShowCheckedModeBanner: false,
      theme: AlloTheme.build(),
      darkTheme: AlloTheme.build(),
      themeMode: ThemeMode.dark,
      routerConfig: router,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AlloColors.ink,
        ),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
