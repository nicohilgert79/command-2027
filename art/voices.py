#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Erzeugt die Funksprüche aus den Satzlisten `game/assets/voices/*.json` mit ElevenLabs.

    python3 art/voices.py design  LISTE [ROLLE…]     je Rolle drei Stimmen entwerfen (Hörproben)
    python3 art/voices.py choose  LISTE ROLLE NUMMER  einen Entwurf als Stimme behalten
    python3 art/voices.py restore LISTE ROLLE NUMMER  dieselbe Stimme noch einmal anlegen, für neue Sätze. Alte Aufnahmen gelten weiter
    python3 art/voices.py speak   LISTE [ROLLE…]     fehlende und geänderte Sätze sprechen lassen
    python3 art/voices.py check   LISTE [ROLLE…]     zurück in Text wandeln und mit der Liste vergleichen
    python3 art/voices.py radio   LISTE [ROLLE…]     Funkklang darüberlegen und ins Spiel schreiben
    python3 art/voices.py drop    LISTE [ROLLE…]     Stimmen bei ElevenLabs löschen, die Aufnahmen bleiben
    python3 art/voices.py credits                      Verbrauch anzeigen

Der Tarif hat weniger Stimmplätze, als es Rollen gibt. Darum geht es Rolle für Rolle: `choose`, `speak`, `check`, `drop`.

Der Schlüssel steht in `~/.config/command2027/elevenlabs.key` oder in `ELEVENLABS_API_KEY`, nie im Projekt.
Rohfassungen und Entwürfe liegen in `hoerproben/` und gehören nicht zum Projekt. Braucht `ffmpeg`.
"""

import base64
import concurrent.futures
import difflib
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
LISTS = ROOT / "game/assets/voices"
WORK = ROOT / "hoerproben"
API = "https://api.elevenlabs.io"
SPEECH = "eleven_v4"
DESIGN = "eleven_ttv_v4"
FORMAT = "output_format=mp3_44100_128"

# Regieanweisung je Anlass. Das Modell spricht sie nicht mit. In der Lagestimme bleibt alles sachlich.
TONE = {
    "attack": "[determined]",
    "smoke": "[urgent]",
    "unload": "[urgent]",
    "retreat": "[urgent]",
    "hit": "[shouting]",
    "annoyed": "[annoyed]",
    "promoted": "[pleased]",
}

# Filter der Stimme, Rauschen (Farbe, Grenzen, Pegel in dB) und ob der Funk beim Auf- und Zumachen knackt
RADIO = {
    "vehicle": ("highpass=f=300:p=2,lowpass=f=3500:p=2,equalizer=f=1500:t=q:w=1:g=4", [("brown", 60, 420, -33), ("pink", 900, 3500, -44)], True),
    "field": ("highpass=f=340:p=2,lowpass=f=3900:p=2,equalizer=f=1900:t=q:w=1:g=4", [("pink", 700, 4200, -41)], True),
    "cockpit": ("highpass=f=420:p=2,lowpass=f=3600:p=2,equalizer=f=1100:t=q:w=1.2:g=5", [("brown", 150, 900, -34), ("white", 2200, 3200, -47)], True),
    "headset": ("highpass=f=220,lowpass=f=5600,equalizer=f=2600:t=q:w=1:g=3", [("pink", 400, 5000, -48)], True),
    "staff": ("highpass=f=110,lowpass=f=10500,equalizer=f=3000:t=q:w=1:g=2", [], False),
}


def key():
    found = os.environ.get("ELEVENLABS_API_KEY") or (pathlib.Path.home() / ".config/command2027/elevenlabs.key").read_text()
    return found.strip()


def ask(path, body=None, form=None, method=None):
    headers = {"xi-api-key": key()}
    data = None
    if form:
        edge = uuid.uuid4().hex
        parts = []
        for name, value in form.items():
            extra = '; filename="satz.mp3"\r\nContent-Type: audio/mpeg' if isinstance(value, bytes) else ""
            value = value if isinstance(value, bytes) else value.encode()
            parts.append(f'--{edge}\r\nContent-Disposition: form-data; name="{name}"{extra}\r\n\r\n'.encode() + value + b"\r\n")
        data = b"".join(parts) + f"--{edge}--\r\n".encode()
        headers["Content-Type"] = f"multipart/form-data; boundary={edge}"
    elif body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    try:
        with urllib.request.urlopen(urllib.request.Request(API + path, data, headers, method=method), timeout=120) as answer:
            return answer.read()
    except urllib.error.HTTPError as problem:
        raise SystemExit(f"{path.split('?')[0]}: HTTP {problem.code} {problem.read()[:400].decode(errors='replace')}")


def lines_of(crew):
    """Alle Sätze einer Rolle als (Dateiname, gesprochener Text, Anlass)."""
    for owner, lines in [("", crew["lines"])] + [(unit + "_", lines) for unit, lines in crew["units"].items()]:
        for occasion, sentences in lines.items():
            for number, sentence in enumerate(sentences, 1):
                # Fremde Sprachen: [gesprochen, deutscher Untertitel]
                yield f"{owner}{occasion}_{number}", sentence if isinstance(sentence, str) else sentence[0], occasion


def load(path):
    return json.loads(path.read_text()) if path.exists() else {}


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent="\t") + "\n")


def drop(name, crews):
    for role in crews:
        voices = load(WORK / "stimmen_ids.json")
        voice = voices.get(f"{name}/{role}")
        if not voice:
            continue
        # Im selben Konto liegen Stimmen anderer Projekte. Gelöscht wird nur, was `choose` angelegt hat.
        title = json.loads(ask(f"/v1/voices/{voice}"))["name"]
        if title != f"c27 {name} {role}":
            raise SystemExit(f"{role}: heißt „{title}“ und bleibt")
        ask(f"/v1/voices/{voice}", method="DELETE")
        voices.pop(f"{name}/{role}")
        save(WORK / "stimmen_ids.json", voices)
        print(role, "gelöscht")


# Der Starter-Tarif erlaubt drei Anfragen zugleich.
def each(jobs, work, at_once=3):
    with concurrent.futures.ThreadPoolExecutor(at_once) as pool:
        return list(pool.map(work, jobs))


def design(name, crews):
    for role, crew in crews.items():
        body = {"voice_description": crew["description"], "text": crew["sample"], "model_id": DESIGN, "guidance_scale": 5}
        previews = json.loads(ask(f"/v1/text-to-voice/design?{FORMAT}", body))["previews"]
        folder = WORK / "entwurf" / name
        folder.mkdir(parents=True, exist_ok=True)
        for number, preview in enumerate(previews, 1):
            (folder / f"{role}_{number}.mp3").write_bytes(base64.b64decode(preview["audio_base_64"]))
        save(folder / f"{role}.json", [preview["generated_voice_id"] for preview in previews])
        print(role, len(previews), "Entwürfe")


def choose(name, crews, role, number):
    drafts = load(WORK / "entwurf" / name / f"{role}.json")
    body = {"voice_name": f"c27 {name} {role}", "voice_description": crews[role]["description"], "generated_voice_id": drafts[number - 1]}
    voices = load(WORK / "stimmen_ids.json")
    voices[f"{name}/{role}"] = json.loads(ask("/v1/text-to-voice", body))["voice_id"]
    save(WORK / "stimmen_ids.json", voices)
    print(role, "nimmt Entwurf", number)


def restore(name, crews, role, number):
    choose(name, crews, role, number)
    voice = load(WORK / "stimmen_ids.json")[f"{name}/{role}"]
    stand = WORK / "roh" / name / role / "stand.json"
    save(stand, {file: [text, voice] for file, (text, _) in load(stand).items()})


def speak(name, crews, language):
    voices = load(WORK / "stimmen_ids.json")
    for role, crew in crews.items():
        folder = WORK / "roh" / name / role
        folder.mkdir(parents=True, exist_ok=True)
        voice = voices[f"{name}/{role}"]
        done = load(folder / "stand.json")
        jobs = [(file, f"{TONE.get(occasion, '') if name != 'staff' else ''} {text}".strip()) for file, text, occasion in lines_of(crew)]
        jobs = [(file, text) for file, text in jobs if done.get(file) != [text, voice] or not (folder / f"{file}.mp3").exists()]

        def work(job):
            file, text = job
            body = {"text": text, "model_id": SPEECH, "language_code": language, "voice_settings": crew.get("settings", {})}
            (folder / f"{file}.mp3").write_bytes(ask(f"/v1/text-to-speech/{voice}?{FORMAT}", body))
            done[file] = [text, voice]

        try:
            each(jobs, work)
        finally:
            save(folder / "stand.json", done)
        print(role, len(jobs), "Sätze gesprochen")


def plain(text):
    # Das russische ё wird oft als е geschrieben.
    return re.sub(r"[^\w ]", "", text.lower().replace("ё", "е")).split()


def check(name, crews, language):
    for role, crew in crews.items():
        folder = WORK / "roh" / name / role
        heard = load(folder / "gehoert.json")
        done = load(folder / "stand.json")

        def work(job):
            file, text, _ = job
            sound = (folder / f"{file}.mp3").read_bytes()
            mark = hashlib.sha256(sound).hexdigest()[:16]
            if heard.get(file, [""])[0] != mark:
                answer = json.loads(ask("/v1/speech-to-text", form={"model_id": "scribe_v2", "language_code": language, "tag_audio_events": "false", "file": sound}))
                heard[file] = [mark, answer["text"]]
            return file, text, heard[file][1]

        try:
            results = each(lines_of(crew), work)
        finally:
            save(folder / "gehoert.json", heard)
        wrong = [r for r in results if difflib.SequenceMatcher(None, "".join(plain(r[1])), "".join(plain(r[2]))).ratio() < 0.9]
        print(f"{role}: {len(results) - len(wrong)} von {len(results)} verstanden")
        for file, text, back in wrong:
            print(f"   {file}: „{text}“ → „{back}“")


def level(path):
    report = subprocess.run(["ffmpeg", "-hide_banner", "-i", path, "-af", "volumedetect", "-f", "null", "-"], capture_output=True, text=True).stderr
    return float(re.search(r"mean_volume: (\S+)", report)[1]), float(re.search(r"Duration: 0+:0+:([\d.]+)", report)[1])


def radio(name, crews):
    for role, crew in crews.items():
        voice, noises, clicks = RADIO[crew["radio"]]
        source = WORK / "roh" / name / role
        target = LISTS / name / role
        target.mkdir(parents=True, exist_ok=True)

        def work(job):
            file = job[0]
            clean = source / f"{file}.wav"
            # Stille vorn und hinten weg, dann Funkfilter und kräftige Verdichtung
            cut = "silenceremove=start_periods=1:start_threshold=-42dB:start_silence=0.02"
            squeeze = "acompressor=threshold=-24dB:ratio=5:attack=3:release=90:makeup=4"
            run = ["ffmpeg", "-v", "error", "-y", "-i", source / f"{file}.mp3", "-ac", "1", "-ar", "32000"]
            subprocess.run(run + ["-af", f"{cut},areverse,{cut},areverse,{voice},{squeeze}", clean], check=True)
            loud, seconds = level(clean)
            lead, tail = (0.07, 0.11) if clicks else (0.0, 0.03)
            total = lead + seconds + tail
            inputs, mix, names = ["-i", clean], [f"[0]volume={-19 - loud:.1f}dB,asoftclip=type=tanh:threshold=0.8,adelay={lead * 1000:.0f},apad=whole_dur={total}[v]"], "[v]"
            for i, (color, low, high, db) in enumerate(noises):
                inputs += ["-f", "lavfi", "-i", f"anoisesrc=color={color}:sample_rate=32000:amplitude=0.5:duration={total}:seed={i + 5}"]
                mix.append(f"[{i + 1}]highpass=f={low},lowpass=f={high},volume={db + 24}dB,afade=t=in:d=0.01,afade=t=out:st={total - 0.02}:d=0.02[n{i}]")
                names += f"[n{i}]"
            if clicks:
                # Rauschsperre: kurz vor dem ersten und nach dem letzten Wort
                i = len(noises) + 1
                inputs += ["-f", "lavfi", "-i", f"anoisesrc=color=white:sample_rate=32000:amplitude=0.5:duration={total}:seed=3"]
                gate = f"between(t,0,0.03)*0.35+between(t,{total - 0.085},{total - 0.015})*0.5"
                mix.append(f"[{i}]highpass=f=700,lowpass=f=3300,volume='{gate}':eval=frame,volume=-15dB[k]")
                names += "[k]"
            mix.append(f"{names}amix=inputs={names.count('[')}:normalize=0,alimiter=limit=0.9:level=false[out]")
            subprocess.run(["ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", ";".join(mix), "-map", "[out]", "-ac", "1", "-ar", "32000",
                "-c:a", "libvorbis", "-q:a", "2", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", target / f"{file}.ogg"], check=True)
            clean.unlink()

        jobs = list(lines_of(crew))
        each(jobs, work, 8)
        for old in target.glob("*.ogg"):
            if old.stem not in [job[0] for job in jobs]:
                print("überzählig:", old.relative_to(ROOT))
        print(role, len(jobs), "Funksprüche")


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    what, *rest = sys.argv[1:]
    if what == "credits":
        account = json.loads(ask("/v1/user/subscription"))
        print(account["character_count"], "von", account["character_limit"], "verbraucht, Stimmen:", account["voice_slots_used"], "von", account["voice_limit"])
        return
    name, *rest = rest
    book = load(LISTS / f"{name}.json")
    crews = book["crews"]
    if what == "choose":
        choose(name, crews, rest[0], int(rest[1]))
        return
    if what == "restore":
        restore(name, crews, rest[0], int(rest[1]))
        return
    crews = {role: crew for role, crew in crews.items() if not rest or role in rest}
    if what == "design":
        design(name, crews)
    elif what == "drop":
        drop(name, crews)
    elif what == "speak":
        speak(name, crews, book["language"])
    elif what == "check":
        check(name, crews, book["language"])
    elif what == "radio":
        radio(name, crews)
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
