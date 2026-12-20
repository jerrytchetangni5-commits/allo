"""Banc d'essai du pipeline VoiceStudio (etape 0 du cahier des charges V2).

Chaine mesuree : audio -> Deepgram Nova-3 -> Gemini Flash -> VoiceStudio -> audio.
Aucune dependance au mobile ni a LiveKit : on mesure les etages, un par un.
"""

__version__ = "0.1.0"
