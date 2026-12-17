#!/usr/bin/env bash
# Etape 0 complete : probe -> create-profile -> run (1 flux puis 2 flux) -> delete-check.
# Aucune cle n'est ecrite ici : elles se lisent dans bench/.env ou server/.env.
#
#   ./run_step0.sh                    # sequence complete, profil supprime a la fin
#   KEEP_PROFILE=1 ./run_step0.sh     # garde le profil (refaire des mesures ensuite)
#   ./run_step0.sh --dry-run          # verifie la chaine sans VoiceStudio ni cles
set -uo pipefail
cd "$(dirname "$0")"

PY=".venv/Scripts/python.exe"
[ -x "$PY" ] || { echo "venv absent : python -m venv .venv && .venv/Scripts/python.exe -m pip install -r requirements.txt"; exit 1; }
export PYTHONPATH=.

REF_WAV="samples/fr_ref_16k.wav"
CONSENT_WAV="samples/consent_fr_16k.wav"
REF_TEXT="$(cat samples/fr_ref_text.txt)"
CONSENT_TEXT="$(cat samples/consent_text.txt)"
THRESHOLD="${THRESHOLD:-1.2}"

if [ "${1:-}" = "--dry-run" ]; then
  echo "### dry-run (aucun service, aucune cle)"
  "$PY" -m voicestudio_bench.cli run --audio "$REF_WAV" --dry-run --runs 1 --streams 2 \
    --threshold "$THRESHOLD"
  exit $?
fi

echo "### 1/5 VoiceStudio repond-il ?"
if ! curl -sf -m 5 http://127.0.0.1:3900/health > /dev/null; then
  echo "VoiceStudio injoignable sur 127.0.0.1:3900."
  echo "  -> demarrer l'app (menu Demarrer > VoiceStudio) et TERMINER son assistant de setup."
  exit 2
fi

echo "### 2/5 moteurs installes"
"$PY" -m voicestudio_bench.cli probe || exit 2
if [ -n "${VOICESTUDIO_MODEL:-}" ]; then MODEL_ARG=(--model "$VOICESTUDIO_MODEL"); else MODEL_ARG=(); fi

echo "### 3/5 creation du profil clone"
CREATE_OUT="$("$PY" -m voicestudio_bench.cli create-profile \
  --ref-audio "$REF_WAV" --ref-text "$REF_TEXT" \
  --consent-audio "$CONSENT_WAV" --consent-text "$CONSENT_TEXT")" || { echo "$CREATE_OUT"; exit 3; }
echo "$CREATE_OUT"
PROFILE_ID="$(printf '%s\n' "$CREATE_OUT" | sed -n 's/^profile_id : //p' | head -1)"
[ -n "$PROFILE_ID" ] || { echo "profile_id introuvable dans la sortie"; exit 3; }

echo "### 4/5 mesures (1 flux puis 2 flux simultanes)"
"$PY" -m voicestudio_bench.cli run --audio "$REF_WAV" --src fr --tgt en \
  --profile-id "$PROFILE_ID" --runs 1 --streams 1 --threshold "$THRESHOLD" \
  --save-audio "${MODEL_ARG[@]}"
"$PY" -m voicestudio_bench.cli run --audio "$REF_WAV" --src fr --tgt es \
  --profile-id "$PROFILE_ID" --runs "${RUNS:-3}" --streams "${STREAMS:-2}" \
  --threshold "$THRESHOLD" --save-audio "${MODEL_ARG[@]}"
STATUS=$?

if [ "${KEEP_PROFILE:-0}" = "1" ]; then
  echo "### 5/5 profil conserve : $PROFILE_ID"
else
  echo "### 5/5 purge du profil (point 2.5.6)"
  REF_TEXT="$REF_TEXT" "$PY" -m voicestudio_bench.cli delete-check \
    --ref-audio "$REF_WAV" --ref-text "$REF_TEXT"
fi
exit $STATUS
