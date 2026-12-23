"""Verification de bout en bout d'un appel traduit, sans telephone.

Cree deux comptes sur le backend local, fait sonner un appel, l'accepte (le
backend demarre alors l'agent de traduction sur la salle), publie un WAV
francais depuis le premier participant et enregistre la voix anglaise recue
par le second.

    backend/.venv/Scripts/python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
    agent/.venv/Scripts/python.exe scripts/e2e-appel.py

Sortie : var/e2e_cloud.wav (voix traduite recue par le destinataire).
"""

import asyncio, json, time, urllib.error, urllib.request, wave
from pathlib import Path
from livekit import rtc

BASE = "http://127.0.0.1:8000"
TAG = str(int(time.time()))[-6:]
WAV = Path("bench/samples/fr_ref_16k.wav")

def post(path, body, cle=None):
    entetes = {"Content-Type": "application/json"}
    if cle:
        entetes["Authorization"] = "Bearer " + cle
    req = urllib.request.Request(BASE + path, data=json.dumps(body).encode(), method="POST", headers=entetes)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        print("ERREUR", path, e.code, e.read().decode()[:200]); raise

def lire_wav():
    with wave.open(str(WAV), "rb") as f:
        return f.readframes(f.getnframes()), f.getframerate()

async def publier(url, jeton, pcm, freq, duree):
    room = rtc.Room()
    await room.connect(url, jeton)
    print("[appelant] connecte :", room.local_participant.identity, "| salle", room.name)
    source = rtc.AudioSource(freq, 1)
    piste = rtc.LocalAudioTrack.create_audio_track("micro", source)
    await room.local_participant.publish_track(piste)
    piece = int(freq * 0.02) * 2
    debut = time.perf_counter(); publie = 0
    for i in range(0, len(pcm), piece):
        morceau = pcm[i:i + piece]
        frame = rtc.AudioFrame(data=morceau, sample_rate=freq, num_channels=1, samples_per_channel=len(morceau)//2)
        await source.capture_frame(frame)
        publie += len(morceau)
        reste = debut + publie / 2 / freq - time.perf_counter()
        if reste > 0:
            await asyncio.sleep(reste)
    print("[appelant] audio publie")
    await asyncio.sleep(duree)
    await room.disconnect()

async def ecouter(url, jeton, duree, sortie):
    room = rtc.Room(); morceaux = []; etat = {"freq": 24000, "n": 0}
    async def lire(track, _pub, participant):
        print("[destinataire] piste de", participant.identity, "recue :", track.name)
        flux = rtc.AudioStream(track)
        async for ev in flux:
            etat["freq"] = ev.frame.sample_rate
            morceaux.append(bytes(ev.frame.data)); etat["n"] += 1
    room.on("track_subscribed", lambda t, p, pa: asyncio.create_task(lire(t, p, pa)))
    await room.connect(url, jeton)
    print("[destinataire] connecte :", room.local_participant.identity)
    await asyncio.sleep(duree)
    await room.disconnect()
    pcm = b"".join(morceaux)
    if pcm:
        with wave.open(str(sortie), "wb") as f:
            f.setnchannels(1); f.setsampwidth(2); f.setframerate(etat["freq"]); f.writeframes(pcm)
        print("[destinataire] %.1f s d'audio traduit recu -> %s" % (len(pcm)/2/etat["freq"], sortie))
    else:
        print("[destinataire] AUCUN audio traduit recu")

async def main():
    a = post("/dev/register", {"nom": "Appelant" + TAG})
    b = post("/dev/register", {"nom": "Destinataire" + TAG})
    cree = post("/dev/calls", {"destinataire": b["user_id"], "langue_source": "fr", "langue_cible": "en"}, a["cle"])
    appel = cree["appel"]; acc1 = cree["livekit"]
    acc2 = post("/dev/calls/%s/accept" % appel["id"], {}, b["cle"])["livekit"]
    print("appel", appel["id"], "| salle", appel["salle"], "| agent lance par le backend")
    j1 = acc1.get("jeton", ""); j2 = acc2.get("jeton", "")
    pcm, freq = lire_wav()
    print("source :", round(len(pcm)/2/freq, 1), "s de français a publier")
    await asyncio.gather(
        publier(acc1["url"], j1, pcm, freq, 25),
        ecouter(acc2["url"], j2, 45, Path("var/e2e_cloud.wav")),
    )
    post("/dev/calls/%s/end" % appel["id"], {}, a["cle"])
    print("appel termine, agent arrete")

asyncio.run(main())
