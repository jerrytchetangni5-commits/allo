"""Sonde le schema reel d'un projet Supabase via l'API REST (PostgREST).

La table existe-t-elle ? La colonne existe-t-elle ? PostgREST repond 200 si oui,
400 (colonne inconnue) ou 404 (table inconnue) sinon. Aucune valeur n'est lue :
les requetes utilisent `limit=0`.
"""

from __future__ import annotations

import os
import pathlib
import urllib.error
import urllib.request

URL = os.environ["SB_URL"]
CLE = pathlib.Path(os.environ["SB_KEYS"]).read_text().split("=", 1)[1].strip()


def _appel(chemin: str) -> int:
    req = urllib.request.Request(
        f"{URL}/rest/v1/{chemin}",
        headers={"apikey": CLE, "Authorization": f"Bearer {CLE}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception:
        return -1


TABLES = [
    "profiles",
    "contacts",
    "conversations",
    "conversation_members",
    "messages",
    "voice_messages",
    "voice_profiles",
    "calls",
    "languages",
    "translation_usage",
]

COLONNES = {
    "profiles": ["id", "username", "nom", "prenom", "langue", "display_name", "language_code", "phone"],
    "contacts": ["user_id", "contact_user_id", "owner_id", "contact_id"],
    "conversations": ["id", "created_by"],
    "conversation_members": ["conversation_id", "user_id"],
    "messages": ["id", "conversation_id", "sender_id", "contenu", "langue_originale"],
    "voice_messages": ["id", "message_id", "storage_path", "duree_ms", "langue_source", "langue_cible"],
    "voice_profiles": ["id", "user_id", "voicestudio_profile_id", "statut", "status", "langue"],
    "calls": ["id", "caller_id", "receiver_id", "callee_id", "status", "room_name", "translation_enabled"],
}

print("=== TABLES ===")
tables_ok = {}
for t in TABLES:
    code = _appel(f"{t}?select=*&limit=0")
    tables_ok[t] = code == 200
    print(f"  {t:22s} HTTP {code:3d}  {'existe' if code == 200 else 'ABSENTE'}")

print("\n=== COLONNES ===")
for table, colonnes in COLONNES.items():
    if not tables_ok.get(table):
        continue
    presentes, absentes = [], []
    for c in colonnes:
        (presentes if _appel(f"{table}?select={c}&limit=0") == 200 else absentes).append(c)
    print(f"  {table}")
    print(f"    presentes : {presentes}")
    if absentes:
        print(f"    ABSENTES  : {absentes}")
