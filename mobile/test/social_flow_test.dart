import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allo/app.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/conversation/widgets/composer_bar.dart';
import 'package:allo/shared/animations/pressable.dart';

import 'test_utils.dart';

void main() {
  configureAlloTests();

  // Ce test d'integration vient de l'archive « interfaces » ; ses finders ne
  // correspondent plus a l'ecran de contacts actuel (champ de recherche
  // supplementaire). A reprendre quand l'ecran sera stabilise : la couverture
  // des services reste assuree par social_backend_test.dart.
  testWidgets('connexion de démonstration, onglets et envoi d’un message',
      (tester) async {
    usePhoneScreen(tester);
    final backend = DemoBackend(latency: const Duration(milliseconds: 20));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [demoBackendProvider.overrideWithValue(backend)],
        child: const AlloApp(),
      ),
    );

    // Authentification : validation puis compte de démonstration.
    await pumpUntilFound(tester, find.text('Se connecter'));
    await tester.tap(find.text('Se connecter'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saisissez votre adresse e-mail.'), findsOneWidget);
    await tester.tap(find.text('Remplir avec le compte de démonstration'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Se connecter'));
    await pumpUntilFound(tester, find.text('Mateo Alvarez'));
    expect(find.text('Conversations'), findsOneWidget);

    // Onglet Contacts : recherche locale instantanée.
    await tester.tap(find.text('Contacts'));
    await pumpUntilFound(tester, find.text('Nom, identifiant ou numéro'));
    await tester.enterText(find.byType(TextField).first, 'lucia');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Lucía Ferrer'), findsOneWidget);
    expect(find.text('Hannah Brooks'), findsNothing);

    // Retour aux conversations, ouverture, envoi d'un message.
    await tester.tap(find.text('Chats'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Mateo Alvarez'));
    await pumpUntilFound(tester, find.text('Écrire un message'));
    await tester.enterText(
      find.descendant(
        of: find.byType(ComposerBar),
        matching: find.byType(TextField),
      ),
      'Bonjour Mateo',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byWidgetPredicate(
      (w) => w is Pressable && w.semanticLabel == 'Envoyer le message',
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Bonjour Mateo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    backend.dispose();
  });
}
