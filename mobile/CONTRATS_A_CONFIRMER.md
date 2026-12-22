# Contrats à confirmer (module Social & Chat)

Rien ci-dessous n'est confirmé par le cahier des charges. Chaque point est isolé
dans UN fichier : le corriger ne touche aucun widget.

| Sujet | Hypothèse du code | À confirmer avec | Fichier à ajuster |
|---|---|---|---|
| Tables et colonnes (`profiles`, `contacts`, `conversations`, `messages`) | noms et colonnes de `SupabaseSchema` | Membre 3 | `lib/core/constants/supabase_schema.dart` |
| Création de la ligne `profiles` à l'inscription | trigger côté base, à partir des métadonnées (`display_name`, `language`, `username`) | Membre 3 | `auth_repository.dart` |
| Statut vocal et besoin du parcours vocal | colonnes `voice_status`, `voice_profile_id`, `voice_onboarding_required` | Membres 3 et 5 | `profile_dto.dart` |
| Règles RLS (lecture des messages, mise à jour de son profil, `read_at`) | l'utilisateur lit ses conversations et modifie sa propre ligne | Membre 3 | repositories Supabase |
| Dernier message et non lus de la liste | calculés sur les 300 messages récents (vue ou fonction SQL souhaitable) | Membre 3 | `conversations_repository.dart` |
| Traduction des messages **texte** | colonnes `translated_body` / `translated_language` remplies par le backend | Membres 1 et 2 | `message_dto.dart` |
| `POST /api/messages/voice` : champs multipart | `audio`, `conversation_id`, `client_id`, `sender_language`, `recipient_language`, `duration_ms` | Membres 1 et 2 | `VoiceRelayContract` |
| `POST /api/messages/voice` : format AAC/MP4 | fichier `.m4a`, AAC-LC mono 16 kHz | Membres 1 et 2 | `voice_recorder_service.dart` |
| `POST /api/messages/voice` : réponse | identifiant lu dans `message_id` ou `id`, sinon ignoré | Membres 1 et 2 | `VoiceRelayContract.parseServerMessageId` |
| Suivi du traitement (transcription, traduction, synthèse) | le backend met à jour la ligne du message (`voice_stage`, chemins audio, transcriptions) et Realtime la relaie | Membres 1, 2, 3 | `message_dto.dart` |
| `DELETE /api/voice/{id}` : signification de `{id}` | `voice_profile_id` du profil | Membres 1 et 2 | `RelayVoiceProfileRepository` |
| Buckets Storage | bucket privé `voice-notes`, URL signées de 30 min | Membre 3 | `SupabaseSchema.voiceBucket` |
| Présence | canal Realtime `allo-presence`, charge `user_id` | Membre 3 | `SupabaseSchema` |
| Historique des appels | **aucune route ni table supposée** : l'onglet affiche « contrat en attente » | Membre 2 | `UnconfiguredCallHistoryRepository` |
| Profil d'un contact, recherche d'utilisateurs inconnus | non définis dans le projet : non proposés | Équipe | — |
