#!/usr/bin/env bash
# Demarre les processus de developpement, chacun dans sa fenetre, avec un journal
# dans var/log/. A relancer apres un redemarrage de la machine.
#
#   ./scripts/dev-up.sh            # livekit, api, reverb, queue, schedule
#   ./scripts/dev-up.sh livekit    # un seul processus
#
# VoiceStudio n'est pas lance ici : app native VoiceStudio, ou
#   cd infra && docker compose up -d voicestudio      (si Docker est installe)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
mkdir -p var/log

start() { # nom, commande
  local name="$1"; shift
  local log="$ROOT/var/log/$name.log"
  echo "  -> $name  (journal : var/log/$name.log)"
  powershell.exe -NoProfile -Command \
    "Start-Process -FilePath 'bash' -ArgumentList '-lc','cd \"$ROOT\" && $* 2>&1 | tee \"$log\"' -WindowStyle Minimized" > /dev/null 2>&1
}

what="${1:-all}"

if [ "$what" = "all" ] || [ "$what" = "livekit" ]; then
  start livekit "./tools/livekit/livekit-server.exe --dev"
fi
if [ "$what" = "all" ] || [ "$what" = "api" ]; then
  start api "cd api && php artisan serve --host=127.0.0.1 --port=8000"
fi
if [ "$what" = "all" ] || [ "$what" = "reverb" ]; then
  start reverb "cd api && php artisan reverb:start"
fi
if [ "$what" = "all" ] || [ "$what" = "queue" ]; then
  start queue "cd api && php artisan queue:work"
fi
if [ "$what" = "all" ] || [ "$what" = "schedule" ]; then
  start schedule "cd api && php artisan schedule:work"
fi

cat <<'EOF'

Verifications :
  curl -s http://127.0.0.1:7880                     # LiveKit (cle devkey/secret en --dev)
  curl -s http://127.0.0.1:8000/api/health          # API (phase 2)
  curl -s http://127.0.0.1:3900/health              # VoiceStudio

L'agent (phase 6) se lance a la main : cd agent && uv run python -m allo_agent dev
EOF
