"""Decoupage de la transcription en segments traduisibles.

Un segment est l'unite envoyee a la traduction puis a la synthese : une phrase ou une
proposition. Ce choix n'est pas cosmetique :

* le produit interdit l'interpretation simultanee (plan, section 3) : on traduit des
  segments, pas un flux continu ;
* la mesure du banc montre que le TTS CPU coute environ deux secondes de calcul par
  seconde d'audio produite : plus le texte est long, plus le premier son arrive tard.
  Decouper est le seul gain de latence qui ne coute rien.

Le module est volontairement pur : pas de reseau, pas d'horloge, pas d'etat global.
On peut donc le tester exhaustivement.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

__all__ = ["Segment", "Segmenter", "split_sentences"]

# Ponctuation qui peut terminer une phrase dans les trois langues du MVP.
_SENTENCE_END = frozenset(".!?…")

# Caracteres fermants qui peuvent suivre la ponctuation finale (« Bonjour ! » »).
_CLOSERS = frozenset("\"'»”’)")

# Espaces multiples, retours a la ligne, tabulations : une transcription n'en a pas
# besoin et ils fausseraient les longueurs.
_WHITESPACE = re.compile(r"\s+")

# Abreviations courantes qui ne terminent pas une phrase. Volontairement limite aux
# formes frequentes a l'oral : une liste trop large ferait rater de vraies fins de phrase.
DEFAULT_ABBREVIATIONS = frozenset(
    {
        # francais
        "m", "mm", "mme", "mmes", "mlle", "mlles", "mr", "dr", "pr", "st", "ste",
        "etc", "cf", "env", "av", "bd", "no", "nos", "p", "pp", "vol", "fig", "art",
        "ex", "approx", "nb", "min", "max",
        # anglais
        "mr", "mrs", "ms", "jr", "sr", "vs", "e.g", "i.e", "dept", "est", "num",
        # espagnol
        "sr", "sra", "srta", "ud", "uds", "pág", "núm",
    }
)

# Tolerance de longueur par defaut : au-dela, on coupe faute de ponctuation.
DEFAULT_MAX_CHARS = 180

# En dessous, un segment ne vaut pas un aller-retour de synthese : on attend la suite.
DEFAULT_MIN_CHARS = 12


@dataclass(frozen=True, slots=True)
class Segment:
    """Un morceau de texte pret a etre traduit.

    Attributes:
        text: texte du segment, espaces normalises, sans espace autour.
        index: numero d'ordre dans la conversation (0, 1, 2...).
        forced: vrai si la coupe a ete imposee par la limite de longueur, faute de
            ponctuation. Utile pour les metriques : un segment force signale souvent
            une transcription sans ponctuation.
    """

    text: str
    index: int
    forced: bool = False

    def __str__(self) -> str:  # pragma: no cover - confort d'affichage
        return self.text


class Segmenter:
    """Decoupe une transcription cumulative en segments stables.

    Le flux d'entree est celui d'un moteur de reconnaissance vocale : a chaque appel,
    on fournit **toute** la transcription de l'enonce courant, qui grandit (resultats
    intermediaires) puis se fige (resultat final).

    Exemple, avec des resultats intermediaires :

        >>> s = Segmenter()
        >>> s.push("Bonjour, je m'appelle Camille.")
        [Segment(text="Bonjour, je m'appelle Camille.", index=0, forced=False)]
        >>> s.push("Bonjour, je m'appelle Camille. J'habite")
        []
        >>> s.push("Bonjour, je m'appelle Camille. J'habite a Lyon.", final=True)
        [Segment(text="J'habite a Lyon.", index=1, forced=False)]

    Un segment deja emis ne l'est jamais deux fois, meme si la transcription cumulee
    est renvoyee plusieurs fois : c'est la garantie dont depend l'auditeur (pas de
    repetition audio).
    """

    def __init__(
        self,
        *,
        max_chars: int = DEFAULT_MAX_CHARS,
        min_chars: int = DEFAULT_MIN_CHARS,
        abbreviations: frozenset[str] | None = None,
    ) -> None:
        if max_chars <= 0:
            raise ValueError("max_chars doit etre strictement positif")
        if min_chars < 0 or min_chars >= max_chars:
            raise ValueError("min_chars doit etre dans [0, max_chars[")

        self._max_chars = max_chars
        self._min_chars = min_chars
        self._abbreviations = abbreviations if abbreviations is not None else DEFAULT_ABBREVIATIONS

        self._utterance = ""  # transcription normalisee de l'enonce courant
        self._consumed = 0  # caracteres de _utterance deja transformes en segments
        self._index = 0  # compteur global de segments

    # ------------------------------------------------------------------ API publique

    def push(self, text: str, *, final: bool = False) -> list[Segment]:
        """Ajoute l'etat courant de la transcription et renvoie les segments clos.

        Args:
            text: transcription **cumulee** de l'enonce courant (pas un delta).
            final: vrai quand le moteur a produit son resultat definitif : le reliquat
                est alors emis, meme s'il est court ou sans ponctuation.

        Returns:
            Les segments nouvellement disponibles, dans l'ordre. Liste vide si rien
            n'est encore clos.
        """
        normalized = _WHITESPACE.sub(" ", text).strip()

        # Le moteur peut raccourcir une transcription intermediaire (correction). Dans ce
        # cas on repart du debut de l'enonce plutot que de produire des offsets faux.
        if len(normalized) < self._consumed:
            self._consumed = 0

        self._utterance = normalized
        segments = self._drain(final=final)

        if final:
            self._utterance = ""
            self._consumed = 0

        return segments

    def flush(self) -> list[Segment]:
        """Force la sortie du reliquat de l'enonce courant (fin d'appel, arret)."""
        if not self._consumed and not self._utterance:
            return []
        segments = self._drain(final=True)
        self._utterance = ""
        self._consumed = 0
        return segments

    def reset(self) -> None:
        """Remet le compteur de segments a zero (nouvel appel)."""
        self._utterance = ""
        self._consumed = 0
        self._index = 0

    @property
    def pending(self) -> str:
        """Texte en attente, pas encore transforme en segment."""
        return self._utterance[self._consumed :].strip()

    # ------------------------------------------------------------------ interne

    def _drain(self, *, final: bool) -> list[Segment]:
        segments: list[Segment] = []

        while True:
            piece, offset, forced = self._take_piece(final=final)
            if piece is None:
                break

            segments.append(Segment(text=piece, index=self._index, forced=forced))
            self._index += 1
            self._consumed += offset + len(piece)

        return segments

    def _take_piece(self, *, final: bool) -> tuple[str | None, int, bool]:
        """Renvoie (texte, decalage_initial, force) du prochain segment, ou None."""
        pending = self._utterance[self._consumed :]

        offset = len(pending) - len(pending.lstrip(" "))
        body = pending.lstrip(" ")
        if not body:
            return None, 0, False

        cut = self._boundary_at_least(body, self._min_chars)
        forced = False

        if cut is None:
            if len(body) > self._max_chars:
                # Aucune ponctuation exploitable : on coupe proprement sur une ponctuation
                # faible ou un espace.
                cut = self._break_point(body, self._max_chars)
                forced = True
            elif final:
                cut = len(body)
            else:
                return None, 0, False
        elif cut > self._max_chars:
            # La phrase se termine bien plus loin que la limite : on la coupe avant, sinon
            # un seul segment monopoliserait la synthese pendant plusieurs secondes.
            cut = self._break_point(body, self._max_chars)
            forced = True

        piece = body[:cut].strip()
        if not piece:
            return None, 0, False

        return piece, offset, forced

    def _boundary_at_least(self, body: str, min_chars: int) -> int | None:
        """Fin du premier segment d'au moins `min_chars`, en absorbant les trop courts."""
        search_from = 0
        while True:
            end = self._next_boundary(body, search_from)
            if end is None:
                return None
            if end >= min_chars:
                return end
            # Segment trop court (ex. « Oui. ») : on le fusionne avec la suite.
            search_from = end

    def _next_boundary(self, body: str, start: int) -> int | None:
        """Premiere fin de phrase trouvee a partir de `start`, ou None."""
        for i in range(start, len(body)):
            if body[i] not in _SENTENCE_END:
                continue

            end = i
            while end < len(body) and body[end] in _SENTENCE_END:
                end += 1

            # Un guillemet fermant peut etre colle (« ! ») ou separe par une espace
            # (« ! » ») : dans les deux cas il appartient a la phrase qui se termine.
            spaced = end
            while spaced < len(body) and body[spaced] == " ":
                spaced += 1
            closers_end = spaced
            while closers_end < len(body) and body[closers_end] in _CLOSERS:
                closers_end += 1
            if closers_end > spaced:
                end = closers_end

            # Une fin de phrase est suivie d'un espace ou de la fin du texte. Ce test
            # ecarte « exemple.fr » et « 3.14 » sans traitement particulier.
            if end < len(body) and body[end] != " ":
                continue

            if body[i] == "." and self._is_abbreviation(body, i):
                continue

            return end

        return None

    def _is_abbreviation(self, body: str, dot: int) -> bool:
        """Vrai si le point a la position `dot` appartient a une abreviation ou initiale."""
        # Le mot peut contenir un trait d'union ou un point (« c-a-d », « e.g »).
        word_start = dot
        while word_start > 0 and (body[word_start - 1].isalpha() or body[word_start - 1] in "-."):
            word_start -= 1

        word = body[word_start:dot]
        if not word:
            return False

        if word.lower() in self._abbreviations:
            return True

        # Initiale seule : « J. Dupont », « A. Martin ».
        return len(word) == 1 and word.isupper()

    def _break_point(self, body: str, limit: int) -> int:
        """Position de coupe la plus lisible avant `limit`.

        On prefere une ponctuation faible (virgule, point-virgule, deux-points) : la
        synthese respire mieux et le sens est mieux preserve qu'une coupe sur un espace
        quelconque.
        """
        for mark in (",", ";", ":"):
            position = body.rfind(mark, self._min_chars, limit + 1)
            if position > 0:
                return position + 1  # la ponctuation reste avec le segment

        space = body.rfind(" ", self._min_chars, limit + 1)
        if space > 0:
            return space

        # Aucun espace (URL, sigle tres long) : coupe seche.
        return limit


def split_sentences(text: str, **kwargs: object) -> list[str]:
    """Raccourci pour decouper un texte deja complet (banc d'essai, tests, outils).

    >>> split_sentences("Bonjour. Comment vas-tu ?")
    ['Bonjour. Comment vas-tu ?']
    """
    segmenter = Segmenter(**kwargs)  # type: ignore[arg-type]
    segments = segmenter.push(text, final=True)
    return [segment.text for segment in segments]
