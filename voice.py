#!/usr/bin/env python3
""""Hey Kyro": wake word, spoken requests and spoken answers, all on this computer.

  voice.py status    is voice set up? one JSON line
  voice.py install   download what voice needs (one time), printing progress
  voice.py remove    delete it again
  voice.py listen    the listener (run with the voice Python, see below)

`install` makes a private Python in ~/.local/share/jarvis/voice with two
packages from PyPI (Vosk, which spots the wake word, and Piper, which speaks)
plus a small English speech model and one voice. Nothing else is installed.

`listen` reads the microphone through PipeWire and only ever listens for the
wake word, with a recognizer that knows nothing but those words. After it
hears one, it records until you stop talking (at most 12 seconds), turns that
into text with Voxtype (Omarchy's dictation tool, also on this computer),
deletes the recording, and prints the text. Audio never leaves the computer
and nothing is saved. Lines it reads on stdin:
  {"say": "text"}     speak it (the wake word is ignored while it talks)
  {"cancel": true}    stop talking
It prints JSON lines: ready, wake, thinking, heard {text}, spoke, error {error}.
"""

import array
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import wave
import zipfile

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, ".local", "share", "jarvis", "voice")
VENV = os.path.join(BASE, "venv")
PY = os.path.join(VENV, "bin", "python")
MODELS = os.path.join(BASE, "models")
VOSK_NAME = "vosk-model-small-en-us-0.15"
VOSK_URL = "https://alphacephei.com/vosk/models/" + VOSK_NAME + ".zip"
VOICE_NAME = "en_US-ryan-medium"
VOICE_URL = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_US/ryan/medium/" + VOICE_NAME
PACKAGES = ["vosk==0.3.45", "piper-tts==1.9.2"]
DONE = os.path.join(BASE, "ready")
RUN = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
TEST_INPUT = os.environ.get("KYRO_VOICE_TEST")   # raw 16 kHz audio instead of the mic, silent output

RATE = 16000
CHUNK = 1600                       # 0.1 s of 16-bit mono
# "Kyro" sounds like "Cairo", which the speech model knows.
NAMES = {"cairo", "cairo's", "kyra", "kiro", "kyro"}
GREET = {"hey", "hi", "okay", "ok", "hay", "a"}
STRIP = re.compile(r"^\W*((hey|hi|okay|ok|a)\W+)?(kyro|kiro|cairo|kairo|kyra|kara|kira|cyro|tyro|hero)\b\W*", re.I)


def out(**kw):
    print(json.dumps(kw), flush=True)


# ---- set up ---------------------------------------------------------------------

def ready():
    return os.path.isfile(DONE) and os.path.isfile(PY)


def status():
    out(installed=ready(), voxtype=bool(shutil.which("voxtype")), recorder=bool(shutil.which("pw-record")))


def fetch(url, dest, label, lo, hi):
    tmp = dest + ".part"
    req = urllib.request.Request(url, headers={"User-Agent": "kyro-dashboard"})
    with urllib.request.urlopen(req, timeout=60) as r, open(tmp, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        got, last = 0, 0
        while True:
            b = r.read(1 << 16)
            if not b:
                break
            f.write(b)
            got += len(b)
            if total and time.time() - last > 0.5:
                last = time.time()
                out(step=label, pct=round(lo + (hi - lo) * got / total))
    os.replace(tmp, dest)


def install():
    try:
        os.makedirs(MODELS, mode=0o700, exist_ok=True)
        if os.path.exists(DONE):
            os.remove(DONE)
        out(step="Making a private Python", pct=2)
        if not os.path.isfile(PY):
            subprocess.run([sys.executable, "-m", "venv", VENV], check=True, capture_output=True)
        out(step="Installing the listener and voice", pct=8)
        r = subprocess.run([PY, "-m", "pip", "install", "--quiet", "--disable-pip-version-check", *PACKAGES],
                           capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError("couldn't install: " + ((r.stderr or r.stdout).strip().splitlines() or ["pip failed"])[-1])
        if not os.path.isdir(os.path.join(MODELS, VOSK_NAME)):
            z = os.path.join(MODELS, "vosk.zip")
            fetch(VOSK_URL, z, "Downloading the wake word model", 40, 70)
            with zipfile.ZipFile(z) as zf:
                for n in zf.namelist():
                    if n.startswith("/") or ".." in n.split("/"):
                        raise RuntimeError("the speech model download looks wrong")
                zf.extractall(MODELS)
            os.remove(z)
        onnx = os.path.join(MODELS, VOICE_NAME + ".onnx")
        if not os.path.isfile(onnx):
            fetch(VOICE_URL + ".onnx.json", onnx + ".json", "Downloading the voice", 70, 72)
            fetch(VOICE_URL + ".onnx", onnx, "Downloading the voice", 72, 98)
        with open(DONE, "w") as f:
            f.write(str(int(time.time())))
        out(step="Done", pct=100, ok=True)
    except Exception as e:
        msg = str(e)
        if "urlopen" in msg or "Name or service" in msg or "timed out" in msg:
            msg = "can't reach the download site right now"
        out(ok=False, error="Voice setup failed: " + msg[:200])
        sys.exit(1)


def remove():
    shutil.rmtree(BASE, ignore_errors=True)
    out(ok=True)


# ---- listen ---------------------------------------------------------------------

def rms(b):
    a = array.array("h", b)
    if not a:
        return 0.0
    return math.sqrt(sum(x * x for x in a) / len(a))


class Speaker:
    def __init__(self):
        from piper_tts import PiperVoice
        self.voice = PiperVoice.load(os.path.join(MODELS, VOICE_NAME + ".onnx"))
        self.proc = None
        self.until = 0.0           # ignore the mic until then (our own voice)
        self.lock = threading.Lock()

    def busy(self):
        return time.time() < self.until or (self.proc is not None and self.proc.poll() is None)

    def say(self, text):
        text = re.sub(r"\s+", " ", str(text)).strip()[:1200]
        if not text:
            return
        path = os.path.join(RUN, "kyro-say.wav")
        with self.lock:
            self.until = time.time() + 600
            try:
                with wave.open(path, "wb") as w:
                    self.voice.synthesize_wav(text, w)
                if TEST_INPUT:
                    out(event="said", seconds=round(os.path.getsize(path) / 44100.0, 1))
                    return
                self.proc = subprocess.Popen(["pw-play", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                self.proc.wait()
            finally:
                self.proc = None
                self.until = time.time() + 0.4
                try:
                    os.remove(path)
                except OSError:
                    pass
        out(event="spoke")

    def cancel(self):
        p = self.proc
        if p:
            p.terminate()


def chime(kind):
    """A short soft tone: up when it starts listening, down when it's done."""
    path = os.path.join(RUN, "kyro-chime-%s.wav" % kind)
    if not os.path.isfile(path):
        notes = [660, 880] if kind == "up" else [740, 554]
        frames = array.array("h")
        for f in notes:
            n = int(RATE * 0.09)
            for i in range(n):
                env = min(1.0, i / 200.0, (n - i) / 400.0)
                frames.append(int(7000 * env * math.sin(2 * math.pi * f * i / RATE)))
        with wave.open(path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(frames.tobytes())
    if not TEST_INPUT:
        subprocess.Popen(["pw-play", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def transcribe(pcm):
    path = os.path.join(RUN, "kyro-heard.wav")
    try:
        with wave.open(path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm)
        r = subprocess.run(["voxtype", "-q", "transcribe", path], capture_output=True, text=True, timeout=60)
        lines = [l.strip() for l in r.stdout.splitlines() if l.strip()]
        text = lines[-1] if lines else ""
    finally:
        try:
            os.remove(path)
        except OSError:
            pass
    if re.fullmatch(r"\W*(thank you|thanks for watching|you)\W*", text, re.I):
        text = ""                  # what Whisper "hears" in silence
    return STRIP.sub("", text).strip()


def wake_end(words):
    """Where the wake word ends (seconds into the stream), or None."""
    for i, w in enumerate(words):
        if w.get("word") in NAMES and (i == 0 or words[i - 1].get("word") in GREET):
            return w.get("end")
    return None


def listen():
    if not ready():
        out(event="error", error="Voice isn't set up yet")
        sys.exit(1)
    from vosk import Model, KaldiRecognizer, SetLogLevel
    SetLogLevel(-1)
    model = Model(os.path.join(MODELS, VOSK_NAME))
    speaker = Speaker()

    def recognizer():
        r = KaldiRecognizer(model, RATE)
        r.SetWords(True)
        r.SetPartialWords(True)
        return r

    def commands():
        for line in sys.stdin:
            try:
                c = json.loads(line)
            except ValueError:
                continue
            if c.get("cancel"):
                speaker.cancel()
            elif c.get("say"):
                threading.Thread(target=speaker.say, args=(c["say"],), daemon=True).start()
        os._exit(0)                # Kyro went away
    threading.Thread(target=commands, daemon=True).start()

    mic = subprocess.Popen(["cat", TEST_INPUT] if TEST_INPUT else
                           ["pw-record", "--rate", str(RATE), "--channels", "1", "--format", "s16", "--raw", "-"],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    out(event="ready")
    rec = recognizer()
    floor = 300.0
    # Audio since the recognizer started (at most the last 20 s), so whatever
    # is said straight after the wake word is kept, however late it's spotted.
    buf, base = bytearray(), 0     # base: stream byte offset of buf[0]
    total = 0

    def read():
        b = mic.stdout.read(CHUNK * 2)
        if not b:
            out(event="error", error="The microphone stopped")
            sys.exit(1)
        return b

    try:
        while True:
            b = read()
            if speaker.busy():
                continue
            floor = floor * 0.98 + min(rms(b), floor * 2) * 0.02
            buf += b
            total += len(b)
            if len(buf) > RATE * 2 * 20:
                cut = len(buf) - RATE * 2 * 10
                del buf[:cut]
                base += cut
            if rec.AcceptWaveform(b):
                end = wake_end(json.loads(rec.Result()).get("result", []))
            else:
                end = wake_end(json.loads(rec.PartialResult()).get("partial_result", []))
            if end is None:
                continue
            speaker.cancel()
            out(event="wake")
            chime("up")
            start = max(0, int(end * RATE) * 2 - base)
            backlog = bytes(buf[start:])
            # Record until a pause after speech, or give up if nothing is said.
            pcm, spoke, quiet, n = bytearray(), False, 0, 0
            loud = max(500.0, floor * 3)
            pos = 0
            while True:
                if pos < len(backlog):
                    c = backlog[pos:pos + CHUNK * 2]
                    pos += CHUNK * 2
                else:
                    c = read()
                pcm += c
                n += 1
                if rms(c) > loud:
                    spoke, quiet = True, 0
                else:
                    quiet += 1
                if (spoke and quiet >= 9) or (not spoke and n >= 50) or n >= 120:
                    break
            chime("down")
            rec, buf, base, total = recognizer(), bytearray(), 0, 0
            if not spoke:
                out(event="heard", text="")
                continue
            out(event="thinking")
            out(event="heard", text=transcribe(bytes(pcm)))
    finally:
        mic.terminate()


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    {"status": status, "install": install, "remove": remove, "listen": listen}.get(cmd, status)()


if __name__ == "__main__":
    main()
