"""Contacts et recherche d'utilisateurs.

La RLS Supabase (`02_securite_realtime_storage.sql`) limite `profiles` a soi-meme et
aux contacts deja acceptes : une recherche globale directe depuis le telephone ne
verrait donc rien. Ces routes passent par le backend (cle service_role) et renvoient
uniquement des champs publics, sans telephone ni e-mail.

Un lien de contact est bidirectionnel pour pouvoir appeler / discuter : chaque sens
existe dans `contacts` avec `statut = 'accepte'` (voir `are_accepted_contacts` et
`ensure_accepted_contact`). `POST /api/contacts` cree une demande `en_attente` ; si
l'autre personne a deja une demande en attente vers nous, les deux sens passent
directement a `accepte`.
"""

from __future__ import annotations

import re

from fastapi import APIRouter, HTTPException, Query, status
from pydantic import BaseModel, Field

from app.deps import CurrentUser, SupabaseDep
from app.services.security import ensure_uuid

router = APIRouter(prefix="/api", tags=["contacts"])

ALLOWED_LANGUAGES = {"fr", "en", "es"}
SEARCH_LIMIT = 20


class ContactCreate(BaseModel):
    contact_user_id: str = Field(min_length=1)


def _public_profile(row: dict, *, include_phone: bool = False) -> dict:
    out = {
        "id": str(row.get("id")),
        "username": row.get("username"),
        "nom": row.get("nom"),
        "prenom": row.get("prenom"),
        "langue": row.get("langue") if row.get("langue") in ALLOWED_LANGUAGES else "fr",
        "avatar_url": row.get("avatar_url"),
    }
    if include_phone:
        out["telephone"] = row.get("telephone")
    return out


def _get_profile(supabase, user_id: str) -> dict | None:
    res = (
        supabase.table("profiles")
        .select("id,username,nom,prenom,langue,avatar_url,telephone")
        .eq("id", user_id)
        .limit(1)
        .execute()
    )
    return res.data[0] if res.data else None


def _find_link(supabase, owner: str, target: str) -> dict | None:
    res = (
        supabase.table("contacts")
        .select("id,user_id,contact_user_id,statut")
        .eq("user_id", owner)
        .eq("contact_user_id", target)
        .limit(1)
        .execute()
    )
    return res.data[0] if res.data else None


def _set_link(supabase, owner: str, target: str, statut: str) -> None:
    existing = _find_link(supabase, owner, target)
    if existing:
        supabase.table("contacts").update({"statut": statut}).eq("user_id", owner).eq(
            "contact_user_id", target
        ).execute()
        return
    try:
        supabase.table("contacts").insert(
            {"user_id": owner, "contact_user_id": target, "statut": statut}
        ).execute()
    except Exception:  # noqa: BLE001 - course entre deux ajouts : la ligne existe deja
        supabase.table("contacts").update({"statut": statut}).eq("user_id", owner).eq(
            "contact_user_id", target
        ).execute()


def _search_pattern(query: str) -> str:
    # Neutralise les jokers PostgREST et caracteres de syntaxe du filtre.
    return re.sub(r"[%_,()\\]", " ", query).strip()


def _relation(
    my_link: dict | None,
    other_link: dict | None,
) -> str:
    if (my_link and my_link.get("statut") == "bloque") or (
        other_link and other_link.get("statut") == "bloque"
    ):
        return "blocked"
    if (
        my_link
        and other_link
        and my_link.get("statut") == "accepte"
        and other_link.get("statut") == "accepte"
    ):
        return "contact"
    if other_link and other_link.get("statut") == "en_attente":
        return "pending_in"
    if my_link and my_link.get("statut") == "en_attente":
        return "pending_out"
    return "none"


@router.get("/users/search")
def search_users(
    user: CurrentUser,
    supabase: SupabaseDep,
    q: str = Query(default="", max_length=100),
) -> dict:
    """Recherche controlee dans l'annuaire public (hors telephone/e-mail)."""
    query = _search_pattern(q)
    if len(query) < 2:
        return {"items": []}

    pattern = f"%{query}%"
    me = user["id"]
    found: dict[str, dict] = {}
    for field in ("username", "prenom", "nom", "telephone"):
        try:
            res = (
                supabase.table("profiles")
                .select("id,username,nom,prenom,langue,avatar_url")
                .ilike(field, pattern)
                .limit(SEARCH_LIMIT)
                .execute()
            )
        except Exception:  # noqa: BLE001 - colonne absente d'un deploiement ancien
            continue
        for row in res.data or []:
            row_id = str(row.get("id") or "")
            if not row_id or row_id == me or row_id in found:
                continue
            found[row_id] = row
            if len(found) >= SEARCH_LIMIT:
                break
        if len(found) >= SEARCH_LIMIT:
            break

    ids = list(found)
    if not ids:
        return {"items": []}

    mine = {
        str(row.get("contact_user_id")): row
        for row in (
            supabase.table("contacts")
            .select("id,user_id,contact_user_id,statut")
            .eq("user_id", me)
            .in_("contact_user_id", ids)
            .execute()
        ).data
        or []
    }
    theirs = {
        str(row.get("user_id")): row
        for row in (
            supabase.table("contacts")
            .select("id,user_id,contact_user_id,statut")
            .eq("contact_user_id", me)
            .in_("user_id", ids)
            .execute()
        ).data
        or []
    }

    items = [
        {
            **_public_profile(row),
            "relation": _relation(mine.get(uid), theirs.get(uid)),
        }
        for uid, row in found.items()
    ]
    items.sort(key=lambda item: str(item.get("username") or "").lower())
    return {"items": items}


@router.get("/contacts")
def list_contacts(user: CurrentUser, supabase: SupabaseDep) -> dict:
    """Contacts acceptes (reciproques) et demandes en attente."""
    me = user["id"]

    def links_for(owner_col: str, owner_value: str, statut: str | None = None) -> list[dict]:
        query = supabase.table("contacts").select("id,user_id,contact_user_id,statut").eq(
            owner_col, owner_value
        )
        if statut:
            query = query.eq("statut", statut)
        return list(query.execute().data or [])

    my_accepted = {str(r["contact_user_id"]) for r in links_for("user_id", me, "accepte")}
    their_accepted = {str(r["user_id"]) for r in links_for("contact_user_id", me, "accepte")}
    accepted_ids = sorted(my_accepted & their_accepted)

    incoming_rows = links_for("contact_user_id", me, "en_attente")
    outgoing_rows = links_for("user_id", me, "en_attente")
    incoming_ids = [str(r["user_id"]) for r in incoming_rows if str(r["user_id"]) not in accepted_ids]
    outgoing_ids = [
        str(r["contact_user_id"])
        for r in outgoing_rows
        if str(r["contact_user_id"]) not in accepted_ids and str(r["contact_user_id"]) not in incoming_ids
    ]

    all_ids = list(dict.fromkeys(accepted_ids + incoming_ids + outgoing_ids))
    profiles: dict[str, dict] = {}
    if all_ids:
        rows = (
            supabase.table("profiles")
            .select("id,username,nom,prenom,langue,avatar_url,telephone")
            .in_("id", all_ids)
            .execute()
        ).data or []
        profiles = {str(row["id"]): row for row in rows}

    def item(uid: str, *, include_phone: bool = False) -> dict | None:
        row = profiles.get(uid)
        return _public_profile(row, include_phone=include_phone) if row else None

    items = [p for uid in accepted_ids if (p := item(uid, include_phone=True))]
    incoming = [p for uid in incoming_ids if (p := item(uid, include_phone=True))]
    outgoing = [p for uid in outgoing_ids if (p := item(uid))]

    items.sort(key=lambda p: str(p.get("username") or "").lower())
    incoming.sort(key=lambda p: str(p.get("username") or "").lower())
    outgoing.sort(key=lambda p: str(p.get("username") or "").lower())
    return {"items": items, "incoming": incoming, "outgoing": outgoing}


@router.post("/contacts", status_code=status.HTTP_201_CREATED)
def add_contact(body: ContactCreate, user: CurrentUser, supabase: SupabaseDep) -> dict:
    me = user["id"]
    target = ensure_uuid(body.contact_user_id, "contact_user_id")
    if target == me:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Impossible de s'ajouter soi-meme")

    profile = _get_profile(supabase, target)
    if not profile:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Utilisateur introuvable")

    mine = _find_link(supabase, me, target)
    theirs = _find_link(supabase, target, me)
    relation = _relation(mine, theirs)
    if relation == "blocked":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Relation bloquee")
    if relation == "contact":
        return {
            "contact": _public_profile(profile),
            "statut": "accepte",
            "relation": "contact",
        }

    if theirs and theirs.get("statut") in {"en_attente", "accepte"}:
        # Demande reciproque : les deux sens deviennent acceptes.
        if theirs.get("statut") == "en_attente":
            _set_link(supabase, target, me, "accepte")
        _set_link(supabase, me, target, "accepte")
        return {
            "contact": _public_profile(profile),
            "statut": "accepte",
            "relation": "contact",
        }

    _set_link(supabase, me, target, "en_attente")
    return {
        "contact": _public_profile(profile),
        "statut": "en_attente",
        "relation": "pending_out",
    }


@router.post("/contacts/{contact_user_id}/accept")
def accept_contact(contact_user_id: str, user: CurrentUser, supabase: SupabaseDep) -> dict:
    me = user["id"]
    other = ensure_uuid(contact_user_id, "contact_user_id")
    theirs = _find_link(supabase, other, me)
    if not theirs:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Demande de contact introuvable")
    if theirs.get("statut") == "bloque":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Relation bloquee")
    profile = _get_profile(supabase, other)
    if not profile:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Utilisateur introuvable")
    if theirs.get("statut") != "accepte":
        _set_link(supabase, other, me, "accepte")
    _set_link(supabase, me, other, "accepte")
    return {
        "contact": _public_profile(profile, include_phone=True),
        "statut": "accepte",
        "relation": "contact",
    }


@router.delete("/contacts/{contact_user_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_contact(contact_user_id: str, user: CurrentUser, supabase: SupabaseDep) -> None:
    me = user["id"]
    other = ensure_uuid(contact_user_id, "contact_user_id")
    if other == me:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Identifiant invalide")
    # Les deux sens sont retires pour que l'autre ne garde pas un contact
    # unilateral qu'il ne peut plus utiliser (appels exiges reciproques).
    supabase.table("contacts").delete().eq("user_id", me).eq("contact_user_id", other).execute()
    supabase.table("contacts").delete().eq("user_id", other).eq("contact_user_id", me).execute()
    return None


__all__ = ["router"]
