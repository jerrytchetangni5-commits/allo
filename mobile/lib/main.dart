import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/app.dart';
import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
    const [DeviceOrientation.portraitUp],
  );

  // Mode réel : UNE seule initialisation de Supabase, ici. Sans configuration
  // (SUPABASE_URL, SUPABASE_ANON_KEY), l'application démarre en démonstration.
  SupabaseService? supabase;
  if (!AlloConfig.isDemo) {
    try {
      supabase = await SupabaseService.initialize(
        url: AlloConfig.supabaseUrl,
        anonKey: AlloConfig.supabaseAnonKey,
      );
    } catch (error) {
      runApp(_StartupError(message: 'Supabase n’a pas pu être initialisé : $error'));
      return;
    }
  }

  runApp(
    ProviderScope(
      overrides: [supabaseServiceProvider.overrideWithValue(supabase)],
      child: const AlloApp(),
    ),
  );
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text(message, textAlign: TextAlign.center)),
          ),
        ),
      ),
    );
  }
}
