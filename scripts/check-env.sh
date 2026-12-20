#!/usr/bin/env bash
# Etat de l'environnement de developpement Allo.
#   ./scripts/check-env.sh
# Sortie : PASS / WARN / FAIL par ligne. Code de sortie 1 s'il reste un FAIL.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

ROOT="$PWD"
FAILS=0
WARNS=0

pass() { printf '  PASS  %s\n' "$1"; }
warn() { printf '  WARN  %s\n' "$1"; WARNS=$((WARNS + 1)); }
fail() { printf '  FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }

section() { printf '\n%s\n' "$1"; }

version_of() { "$@" 2>&1 | head -1; }

section "Chaine PHP / API"
if command -v php > /dev/null; then
  php_version="$(php -r 'echo PHP_VERSION;' 2>/dev/null)"
  case "$php_version" in
    8.4.*|8.5.*) pass "PHP $php_version" ;;
    8.3.*) warn "PHP $php_version — Laravel 13 accepte 8.3, la cible du plan est 8.4 (Laragon > PHP > Version)" ;;
    *) fail "PHP $php_version — Laravel 13 exige 8.3 a 8.5" ;;
  esac
else
  fail "php absent du PATH"
fi
command -v composer > /dev/null && pass "Composer $(composer --version --no-ansi 2>/dev/null | sed 's/Composer version //;s/ .*//')" || fail "composer absent"
[ -f "$ROOT/api/artisan" ] && pass "projet Laravel present (api/ : $(cd api && php artisan --version 2>/dev/null | sed 's/Laravel Framework //'))" || fail "api/ absent"
[ -f "$ROOT/api/.env" ] && pass "api/.env present" || fail "api/.env absent (cp api/.env.example api/.env && php artisan key:generate)"
[ -f "$ROOT/api/vendor/autoload.php" ] && pass "dependances Composer installees" || fail "api/vendor absent (composer install)"

section "Base de donnees (MySQL)"
if mysql -u root -e "select 1" > /dev/null 2>&1; then
  pass "MySQL repond — $(mysql -u root -N -e 'select version()' 2>/dev/null)"
  mysql -u root -e "use allo" 2>/dev/null && pass "base 'allo' presente" || fail "base 'allo' absente (CREATE DATABASE allo CHARACTER SET utf8mb4)"
else
  fail "MySQL injoignable sur 127.0.0.1:3306 (demarrer Laragon)"
fi

section "Agent Python"
command -v python > /dev/null && pass "Python $(python -V 2>&1 | sed 's/Python //')" || fail "python absent"
UV="${UV_BIN:-$HOME/.local/bin/uv.exe}"
if command -v uv > /dev/null; then UV=uv; fi
if [ -x "$UV" ] || command -v "$UV" > /dev/null; then
  pass "uv $("$UV" --version 2>/dev/null | sed 's/uv //')  ($UV)"
else
  fail "uv absent (irm https://astral.sh/uv/install.ps1 | iex)"
fi
if [ -x "$ROOT/agent/.venv/Scripts/python.exe" ]; then
  pass "agent/.venv — $(cd agent && .venv/Scripts/python.exe -c "import importlib.metadata as m; print('livekit-agents', m.version('livekit-agents'))" 2>/dev/null)"
else
  fail "agent/.venv absent (cd agent && uv sync)"
fi

section "Media (LiveKit)"
LK="$ROOT/tools/livekit/livekit-server.exe"
if [ -x "$LK" ]; then
  pass "livekit-server $("$LK" --version 2>&1 | tail -1)"
else
  fail "tools/livekit/livekit-server.exe absent (voir docs/01-etat-des-lieux.md)"
fi
if curl -sf -m 3 http://127.0.0.1:7880 > /dev/null 2>&1; then
  pass "serveur LiveKit actif sur 127.0.0.1:7880"
else
  warn "serveur LiveKit arrete (tools/livekit/livekit-server.exe --dev)"
fi

section "VoiceStudio (clonage et synthese)"
if curl -sf -m 5 http://127.0.0.1:3900/health > /dev/null 2>&1; then
  pass "VoiceStudio repond sur 127.0.0.1:3900"
else
  warn "VoiceStudio ne repond pas sur 127.0.0.1:3900 (app native, ou docker compose up -d voicestudio)"
fi
if command -v docker > /dev/null 2>&1; then
  pass "Docker $(docker --version 2>/dev/null | sed 's/Docker version //;s/,.*//')"
else
  warn "Docker absent — infra/docker-compose.yml pret mais inutilisable (phase 8)"
fi

section "Cles et secrets (presence seulement, valeurs jamais affichees)"
check_key() { # fichier, VARIABLE
  if [ ! -f "$1" ]; then printf '  WARN  %s : fichier absent\n' "$1"; WARNS=$((WARNS + 1)); return; fi
  if grep -qE "^$2=.+" "$1"; then pass "$(basename "$1") : $2 renseignee"; else warn "$(basename "$1") : $2 vide"; fi
}
check_key "$ROOT/api/.env" LIVEKIT_API_KEY
check_key "$ROOT/api/.env" LIVEKIT_API_SECRET
check_key "$ROOT/api/.env" INTERNAL_API_SECRET
check_key "$ROOT/agent/.env" DEEPGRAM_API_KEY
check_key "$ROOT/agent/.env" GEMINI_API_KEY
check_key "$ROOT/agent/.env" GEMINI_MODEL
check_key "$ROOT/agent/.env" VOICESTUDIO_API_KEY

section "Depot"
if git -C "$ROOT" rev-parse --git-dir > /dev/null 2>&1; then
  pass "depot git — $(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 0) commit(s)"
else
  fail "depot git absent"
fi

printf '\n%d FAIL, %d WARN\n' "$FAILS" "$WARNS"
[ "$FAILS" -eq 0 ] || exit 1
