import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/models/user_profile.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/language_mark.dart';

/// Avatar, nom d'affichage, identifiant, e-mail ou numéro, langue principale.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.profile,
    required this.onEditName,
  });

  final UserProfile profile;
  final VoidCallback onEditName;

  @override
  Widget build(BuildContext context) {
    final username = profile.username;
    final contactLine = profile.contactLine;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ContactAvatar(
          name: profile.displayName,
          imageUrl: profile.avatarUrl,
          size: AlloSize.avatarLg,
        ),
        const SizedBox(width: AlloSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(profile.displayName, style: AlloText.title),
              ),
              if (username != null) ...[
                const SizedBox(height: AlloSpace.xxs),
                Text(
                  '@$username',
                  style: AlloText.body.copyWith(color: AlloColors.stone),
                ),
              ],
              if (contactLine.isNotEmpty) ...[
                const SizedBox(height: AlloSpace.xxs),
                Text(
                  contactLine,
                  style: AlloText.body.copyWith(color: AlloColors.stone),
                ),
              ],
              const SizedBox(height: AlloSpace.sm),
              Row(
                children: [
                  LanguageMark(profile.language, selected: true),
                  const SizedBox(width: AlloSpace.sm),
                  Flexible(
                    child: Text(
                      profile.language.nativeName,
                      style: AlloText.label,
                    ),
                  ),
                ],
              ),
              AlloButton(
                label: 'Modifier le nom',
                variant: AlloButtonVariant.quiet,
                expand: false,
                onPressed: onEditName,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
