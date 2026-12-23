# Banc d'essai VoiceStudio

Point de depart recommande avant tout developpement mobile:

1. Installer VoiceStudio 0.6.1 epingle dans Docker.
2. Activer PocketTTS sur CPU pour le MVP.
3. Envoyer un echantillon francais a Deepgram Nova-3.
4. Traduire vers l'anglais ou l'espagnol avec Gemini 3.x Flash.
5. Creer un profil VoiceStudio clone.
6. Mesurer pour chaque segment:
   - latence jusqu'au premier fragment;
   - facteur temps reel;
   - memoire;
   - nombre de flux simultanes;
   - qualite du clone.
7. Tester DELETE du profil et la purge effective des fichiers.

Seuil initial: mediane du premier fragment <= 1,2 s, deux flux simultanes tenus,
flux continu sans coupure et clone juge reconnaissable par la majorite de trois testeurs.
