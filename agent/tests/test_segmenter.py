"""Tests du segmentateur.

Aucun reseau, aucune horloge : le segmentateur est pur, donc chaque cas est reproductible.
On teste le comportement attendu (segments produits), pas l'implementation.
"""

from __future__ import annotations

import pytest

from allo_agent.pipeline import Segmenter, split_sentences


def texts(segments: list) -> list[str]:
    return [segment.text for segment in segments]


# --------------------------------------------------------------------- cas nominaux


def test_deux_phrases_donnent_deux_segments():
    segmenter = Segmenter()

    segments = segmenter.push("Bonjour, je m'appelle Camille. J'habite a Lyon.")

    assert texts(segments) == ["Bonjour, je m'appelle Camille.", "J'habite a Lyon."]
    assert [segment.index for segment in segments] == [0, 1]
    assert all(not segment.forced for segment in segments)


def test_sans_ponctuation_rien_n_est_emis_avant_le_final():
    segmenter = Segmenter()

    assert segmenter.push("Bonjour je m'appelle Camille") == []
    assert segmenter.pending == "Bonjour je m'appelle Camille"

    segments = segmenter.push("Bonjour je m'appelle Camille", final=True)

    assert texts(segments) == ["Bonjour je m'appelle Camille"]


def test_une_transcription_cumulee_n_emet_pas_deux_fois_le_meme_segment():
    segmenter = Segmenter()
    debut = "Premier phrase assez longue ici. Deuxieme"

    premier = segmenter.push(debut)
    assert texts(premier) == ["Premier phrase assez longue ici."]

    # Le moteur renvoie la meme transcription, un peu plus longue : rien de nouveau.
    assert segmenter.push(debut + " partie") == []

    dernier = segmenter.push(debut + " partie se termine.", final=True)
    assert texts(dernier) == ["Deuxieme partie se termine."]


def test_le_texte_est_normalise():
    segmenter = Segmenter()

    segments = segmenter.push("Bonjour,\n\n  je   m'appelle\tCamille. J'habite a Lyon.")

    assert texts(segments) == ["Bonjour, je m'appelle Camille.", "J'habite a Lyon."]


# --------------------------------------------------------------------- ponctuation fine


def test_une_abreviation_ne_termine_pas_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Bonjour M. Dupont, comment allez-vous ?")

    assert texts(segments) == ["Bonjour M. Dupont, comment allez-vous ?"]


def test_une_initiale_ne_termine_pas_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("J. Martin arrive demain.")

    assert texts(segments) == ["J. Martin arrive demain."]


def test_un_nombre_decimal_ne_termine_pas_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Il fait 3.14 degres. C'est froid.")

    assert texts(segments) == ["Il fait 3.14 degres.", "C'est froid."]


def test_un_nom_de_domaine_ne_termine_pas_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Le site exemple.fr est lent. Essaie encore.")

    assert texts(segments) == ["Le site exemple.fr est lent.", "Essaie encore."]


def test_une_suite_de_ponctuation_forme_une_seule_fin():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Vraiment ?! Je n'y crois pas.")

    assert texts(segments) == ["Vraiment ?!", "Je n'y crois pas."]


def test_les_points_de_suspension_terminent_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Je ne sais pas vraiment… Peut-etre demain.")

    assert texts(segments) == ["Je ne sais pas vraiment…", "Peut-etre demain."]


def test_la_ponctuation_inversee_espagnole_est_geree():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("¿Vienes mañana? Sí, claro.")

    assert texts(segments) == ["¿Vienes mañana?", "Sí, claro."]


def test_un_guillemet_fermant_reste_avec_la_phrase():
    segmenter = Segmenter(min_chars=0)

    segments = segmenter.push("Il a dit « bonjour ! » puis il est parti.")

    assert texts(segments) == ["Il a dit « bonjour ! »", "puis il est parti."]


# --------------------------------------------------------------------- longueurs


def test_un_segment_trop_court_est_fusionne_avec_le_suivant():
    segmenter = Segmenter(min_chars=20)

    segments = segmenter.push("Oui. Voici une phrase assez longue pour etre gardée.")

    assert texts(segments) == ["Oui. Voici une phrase assez longue pour etre gardée."]


def test_une_phrase_trop_longue_est_coupee_sur_un_espace():
    texte = "nous devons absolument parler de ce sujet avant demain matin sans faute"
    segmenter = Segmenter(max_chars=30, min_chars=5)

    segments = segmenter.push(texte, final=True)

    assert len(segments) >= 2
    assert all(len(segment.text) <= 30 for segment in segments)
    assert segments[0].forced is True
    # Aucune coupe au milieu d'un mot.
    assert texte.startswith(segments[0].text)
    for segment in segments[:-1]:
        assert texte[texte.index(segment.text) + len(segment.text)] == " "
    # Rien n'est perdu.
    assert " ".join(texts(segments)) == texte


def test_un_mot_unique_trop_long_est_coupe_sechement():
    segmenter = Segmenter(max_chars=10, min_chars=2)

    segments = segmenter.push("a" * 25, final=True)

    assert [len(segment.text) for segment in segments] == [10, 10, 5]
    # Les deux premieres coupes sont imposees par la limite ; la derniere est le
    # reliquat emis a la fin de l'enonce, donc pas marquee comme forcee.
    assert [segment.forced for segment in segments] == [True, True, False]


# --------------------------------------------------------------------- cycle de vie


def test_flush_force_la_sortie_du_reliquat():
    segmenter = Segmenter()

    assert segmenter.push("Une phrase en cours sans point") == []

    segments = segmenter.flush()

    assert texts(segments) == ["Une phrase en cours sans point"]
    assert segmenter.pending == ""
    assert segmenter.flush() == []


def test_l_index_continue_d_un_enonce_a_l_autre():
    segmenter = Segmenter(min_chars=0)

    premier = segmenter.push("Bonjour.", final=True)
    second = segmenter.push("Au revoir.", final=True)

    assert [segment.index for segment in premier] == [0]
    assert [segment.index for segment in second] == [1]


def test_reset_repart_de_zero():
    segmenter = Segmenter(min_chars=0)

    segmenter.push("Bonjour.", final=True)
    segmenter.reset()
    segments = segmenter.push("Au revoir.", final=True)

    assert [segment.index for segment in segments] == [0]


def test_une_transcription_qui_se_raccourcit_ne_plante_pas():
    segmenter = Segmenter(min_chars=0)

    segmenter.push("Bonjour je m'appelle Camille et j'habite a Lyon")
    # Le moteur corrige et renvoie une transcription plus courte.
    segments = segmenter.push("Bonjour Camille.", final=True)

    assert texts(segments) == ["Bonjour Camille."]


def test_entree_vide_ne_produit_rien():
    segmenter = Segmenter()

    assert segmenter.push("") == []
    assert segmenter.push("   ") == []
    assert segmenter.flush() == []


# --------------------------------------------------------------------- parametres


def test_validation_des_parametres():
    with pytest.raises(ValueError):
        Segmenter(max_chars=0)

    with pytest.raises(ValueError):
        Segmenter(max_chars=10, min_chars=10)

    with pytest.raises(ValueError):
        Segmenter(min_chars=-1)


def test_un_jeu_d_abreviations_personnalise_est_respecte():
    segmenter = Segmenter(min_chars=0, abbreviations=frozenset({"c-a-d"}))

    segments = segmenter.push("Il est la, c-a-d. le chef.")

    assert texts(segments) == ["Il est la, c-a-d. le chef."]


# --------------------------------------------------------------------- raccourci


def test_split_sentences_sur_un_texte_complet():
    assert split_sentences(
        "Bonjour, je m'appelle Camille. J'habite a Lyon et je travaille ici."
    ) == ["Bonjour, je m'appelle Camille.", "J'habite a Lyon et je travaille ici."]


def test_split_sentences_fusionne_les_fragments_courts():
    assert split_sentences("Bonjour. Comment vas-tu ?") == ["Bonjour. Comment vas-tu ?"]


def test_une_coupe_trop_longue_prefere_une_virgule():
    texte = (
        "Je vais prendre le train de neuf heures pour rejoindre mes amis, "
        "et nous mangerons ensemble dans un petit restaurant."
    )
    segmenter = Segmenter(max_chars=90, min_chars=5)

    segments = segmenter.push(texte, final=True)

    assert len(segments) >= 2
    assert segments[0].forced is True
    assert segments[0].text.endswith(",")
    assert all(len(segment.text) <= 90 for segment in segments)
    assert " ".join(texts(segments)) == texte
