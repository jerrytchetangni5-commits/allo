"""Detection des enonces dans un flux audio continu.

Un appel produit un flux sans fin ; la traduction a besoin d'unites finies. Ce module
decoupe le flux en **enonces** : on accumule pendant que la personne parle, et on rend le
bloc quand elle se tait assez longtemps.

Choix assumes pour le MVP :

* detection d'energie (RMS), pas de VAD neuronal : moins precis dans un lieu bruyant,
  mais sans modele a charger, donc demarrage instantane et comportement previsible ;
* duree de silence reglable : c'est le compromis central. Trop court, on coupe les
  phrases en deux ; trop long, on fait attendre l'auditeur ;
* duree maximale : au-dela, on rend l'enonce de force pour ne jamais accumuler sans fin.

Le detecteur est pur (aucune horloge, aucun reseau) : chaque test est reproductible.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .audio import duration_s, rms

__all__ = ["UtteranceDetector", "UtteranceSettings"]


@dataclass(frozen=True, slots=True)
class UtteranceSettings:
    """Reglages de decoupage, en millisecondes et en energie.

    Attributes:
        silence_ms: silence qui clot un enonce.
        min_ms: en dessous, un bruit bref est jete (toux, claquement de porte).
        max_ms: duree maximale d'un enonce ; au-dela on coupe pour ne pas attendre.
        energy_threshold: RMS en dessous duquel un bloc est considere comme du silence.
            Le PCM16 va jusqu'a 32768 ; 400 correspond a un bruit de fond faible.
        pad_ms: petit silence conserve avant le debut de la parole, pour ne pas amputer
            la premiere syllabe.
    """

    silence_ms: int = 600
    min_ms: int = 300
    max_ms: int = 15_000
    energy_threshold: float = 400.0
    pad_ms: int = 100

    def __post_init__(self) -> None:
        if self.silence_ms <= 0:
            raise ValueError("silence_ms doit etre strictement positif")
        if self.min_ms < 0 or self.min_ms >= self.max_ms:
            raise ValueError("min_ms doit etre dans [0, max_ms[")
        if self.max_ms <= 0:
            raise ValueError("max_ms doit etre strictement positif")
        if self.energy_threshold < 0:
            raise ValueError("energy_threshold doit etre positif ou nul")


@dataclass(slots=True)
class _State:
    """Etat interne : enonce en cours et longueur de silence observee."""

    chunks: list[bytes] = field(default_factory=list)
    samples: int = 0
    # Echantillons de parole uniquement : c'est cette duree qui decide si un enonce
    # merite un appel (un toussement suivi de silence ne doit pas passer).
    speech_samples: int = 0
    # Silence observe depuis la derniere parole (silence de cloture compris).
    silence_samples: int = 0
    speaking: bool = False


class UtteranceDetector:
    """Accumule des blocs PCM16 et rend les enonces termines.

    Exemple :

        >>> detecteur = UtteranceDetector(sample_rate=16000)
        >>> detecteur.push(parole)          # pendant que la personne parle
        []
        >>> detecteur.push(silence_de_700ms)  # elle se tait
        [<enonce complet>]
    """

    def __init__(
        self,
        *,
        sample_rate: int,
        settings: UtteranceSettings | None = None,
    ) -> None:
        if sample_rate <= 0:
            raise ValueError("sample_rate doit etre strictement positif")

        self._sample_rate = sample_rate
        self._settings = settings or UtteranceSettings()
        self._state = _State()

    # ------------------------------------------------------------------ proprietes

    @property
    def settings(self) -> UtteranceSettings:
        """Reglages en vigueur (utile aux tests et aux journaux)."""
        return self._settings

    @property
    def is_speaking(self) -> bool:
        """Vrai si un enonce est en cours d'accumulation."""
        return self._state.speaking

    # ------------------------------------------------------------------ API

    def push(self, pcm: bytes) -> list[bytes]:
        """Ajoute un bloc PCM16 et rend la liste des enonces completes par ce bloc."""
        if not pcm:
            return []

        state = self._state
        complet: list[bytes] = []

        state.chunks.append(pcm)
        state.samples += self._samples(pcm)

        if rms(pcm) >= self._settings.energy_threshold:
            state.speaking = True
            state.speech_samples += self._samples(pcm)
            state.silence_samples = 0
        else:
            state.silence_samples += self._samples(pcm)

        if not state.speaking:
            # Silence avant toute parole : on ne garde qu'une petite amorce, sinon la
            # memoire grandit a chaque seconde d'attente.
            self._trim_leading_silence()
            return []

        if self._ms(state.silence_samples) >= self._settings.silence_ms:
            enonce = self._take()
            if enonce is not None:
                complet.append(enonce)
            return complet

        if self._ms(state.samples) >= self._settings.max_ms:
            enonce = self._take()
            if enonce is not None:
                complet.append(enonce)

        return complet

    def flush(self) -> list[bytes]:
        """Rend l'enonce en cours (fin d'appel, changement de locuteur)."""
        enonce = self._take()
        return [enonce] if enonce is not None else []

    def reset(self) -> None:
        """Efface tout etat non rendu."""
        self._state = _State()

    # ------------------------------------------------------------------ interne

    def _take(self) -> bytes | None:
        """Vide l'etat et rend l'enonce, ou None s'il est trop court pour valoir un appel."""
        self._trim_trailing_silence()

        state = self._state
        pcm = b"".join(state.chunks)
        duree_parlee = self._ms(state.speech_samples)

        self._state = _State()

        if duree_parlee < self._settings.min_ms:
            return None

        return pcm

    def _trim_trailing_silence(self) -> None:
        """Ne conserve que `pad_ms` de silence apres la derniere parole.

        Sans cela, chaque enonce traine jusqu'a une seconde de silence final : inutile
        pour la transcription, et cela fausse la mesure de duree parlee.
        """
        state = self._state
        garder = self._bytes_for_ms(self._settings.pad_ms)
        surplus = state.silence_samples * 2 - garder

        while surplus > 0 and state.chunks:
            dernier = state.chunks[-1]
            if len(dernier) <= surplus:
                surplus -= len(dernier)
                state.samples -= self._samples(dernier)
                state.chunks.pop()
            else:
                state.chunks[-1] = dernier[:-surplus]
                state.samples -= self._samples(dernier[-surplus:])
                surplus = 0

    def _trim_leading_silence(self) -> None:
        """Conserve au plus `pad_ms` de silence avant la parole."""
        state = self._state
        garder = self._bytes_for_ms(self._settings.pad_ms)

        total = sum(len(chunk) for chunk in state.chunks)
        surplus = total - garder
        if surplus <= 0:
            return

        # On jette depuis le debut, bloc par bloc.
        while surplus > 0 and state.chunks:
            premier = state.chunks[0]
            if len(premier) <= surplus:
                surplus -= len(premier)
                state.samples -= self._samples(premier)
                state.chunks.pop(0)
            else:
                state.chunks[0] = premier[surplus:]
                state.samples -= self._samples(premier[:surplus])
                surplus = 0

    def _samples(self, pcm: bytes) -> int:
        return len(pcm) // 2

    def _ms(self, samples: int) -> float:
        return samples * 1000.0 / self._sample_rate

    def _bytes_for_ms(self, ms: float) -> int:
        return int(self._sample_rate * ms / 1000.0) * 2

    def enonce_duration_s(self, pcm: bytes) -> float:
        """Duree d'un enonce rendu (confort pour les journaux et les metriques)."""
        return duration_s(pcm, self._sample_rate)
