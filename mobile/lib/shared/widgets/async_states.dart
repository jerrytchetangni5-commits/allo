import 'package:flutter/material.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// État de chargement : le fil qui avance et une phrase.
class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label = 'Chargement…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 120, child: ThreadProgress()),
              const SizedBox(height: AlloSpace.lg),
              Text(label, style: AlloText.body.copyWith(color: AlloColors.stone)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Liste vide : un titre, une explication et, au besoin, une action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AlloSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, textAlign: TextAlign.center, style: AlloText.title),
            const SizedBox(height: AlloSpace.md),
            Text(
              body,
              textAlign: TextAlign.center,
              style: AlloText.body.copyWith(color: AlloColors.stone),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AlloSpace.xl),
              AlloButton(
                label: actionLabel!,
                expand: false,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Erreur compréhensible, avec une action pour réessayer.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.failure,
    required this.onRetry,
    this.title = 'Impossible de charger',
  });

  final AppFailure failure;
  final VoidCallback onRetry;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AlloSpace.xl),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, textAlign: TextAlign.center, style: AlloText.title),
              const SizedBox(height: AlloSpace.md),
              Text(
                failure.message,
                textAlign: TextAlign.center,
                style: AlloText.body.copyWith(color: AlloColors.madderSoft),
              ),
              const SizedBox(height: AlloSpace.xl),
              AlloButton(
                label: failure.kind == FailureKind.contractPending
                    ? 'Vérifier à nouveau'
                    : 'Réessayer',
                variant: AlloButtonVariant.outline,
                expand: false,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Encart d'information ou d'erreur : un filet vertical et une phrase.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final tone = isError ? AlloColors.madderSoft : AlloColors.amber;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.only(left: AlloSpace.md),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: tone, width: 2)),
        ),
        child: Text(
          message,
          style: AlloText.body.copyWith(
            color: isError ? AlloColors.madderSoft : AlloColors.stone,
          ),
        ),
      ),
    );
  }
}
