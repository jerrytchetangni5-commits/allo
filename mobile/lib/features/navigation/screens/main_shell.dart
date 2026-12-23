import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/features/chats/providers/chats_providers.dart';
import 'package:allo/features/navigation/widgets/allo_nav_bar.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';

/// Coque de l'application : fond commun, onglets (état conservé) et barre de
/// navigation. Le retour système depuis un autre onglet ramène aux Chats.
class MainShell extends ConsumerWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadTotalProvider);
    return PopScope(
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) navigationShell.goBranch(0);
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: AlloBackdrop(
          child: SafeArea(bottom: false, child: navigationShell),
        ),
        bottomNavigationBar: AlloNavBar(
          currentIndex: navigationShell.currentIndex,
          unreadChats: unread,
          onSelected: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
        ),
      ),
    );
  }
}
