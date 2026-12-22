import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'core/router/app_router.dart';
import 'features/auth/auth_gate.dart';

class AlloApp extends ConsumerWidget {
  const AlloApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      title: 'Allo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF25D366),
        useMaterial3: true,
      ),
    );
  }
}

class _ConfigMissingScreen extends StatelessWidget {
  const _ConfigMissingScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configuration manquante')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Variables manquantes :',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...AppConfig.missingKeys.map((k) => Text('• $k')),
              const SizedBox(height: 20),
              const Text(
                '1) Copie frontend/.env.example vers frontend/.env\n'
                '2) Remplace la clé publishable (jamais la clé secrète)\n'
                '3) Lance : powershell -File run_dev.ps1',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
