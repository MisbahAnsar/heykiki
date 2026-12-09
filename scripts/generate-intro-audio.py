#!/usr/bin/env python3
"""Generate bundled intro/preview WAVs with Cartesia sonic-3. Reads CARTESIA_API_KEY from
website/.env.local or the environment. Never prints the key. Safe to re-run."""
from __future__ import annotations

import json
import os
import pathlib
import struct
import sys
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "Resources" / "Sounds"
VOICE = "9626c31c-bec5-4cca-baa8-f8ba9e84c8bc"
CLIPS = {
    "kiki-intro": "Hi, I'm Kiki. I live in your notch. Ask me to search, play a song, start a timer, or save a note, and I'll do it.",
    "voice-kiki": "Hi, I'm Kiki.",
    "voice-ember": "Hi, I'm Ember.",
    "voice-harbor": "Hi, I'm Harbor.",
}


def load_key() -> str:
    env_path = ROOT / "website" / ".env.local"
    if env_path.exists():
        for line in env_path.read_text().splitlines():
            line = line.strip()
            if line.startswith("CARTESIA_API_KEY=") and not line.startswith("#"):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    return os.environ.get("CARTESIA_API_KEY", "")


def silence_wav(path: pathlib.Path, seconds: float = 0.6) -> None:
    rate, nch, sw = 22050, 1, 2
    n = int(rate * seconds)
    data = b"\x00" * (n * nch * sw)
    path.write_bytes(_wav(data, rate, nch, sw))


def _wav(pcm: bytes, rate: int, nch: int, sw: int) -> bytes:
    data_size = len(pcm)
    return b"".join(
        [
            b"RIFF",
            struct.pack("<I", 36 + data_size),
            b"WAVEfmt ",
            struct.pack("<IHHIIHH", 16, 1, nch, rate, rate * nch * sw, nch * sw, sw * 8),
            b"data",
            struct.pack("<I", data_size),
            pcm,
        ]
    )


def synthesize(text: str, key: str) -> bytes:
    body = json.dumps(
        {
            "model_id": "sonic-3",
            "transcript": text,
            "voice": {"mode": "id", "id": VOICE},
            "output_format": {"container": "wav", "encoding": "pcm_s16le", "sample_rate": 44100},
        }
    ).encode()
    req = urllib.request.Request(
        "https://api.cartesia.ai/tts/bytes",
        data=body,
        headers={
            "X-API-Key": key,
            "Cartesia-Version": "2025-04-16",
            "content-type": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=90) as resp:
        return resp.read()


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    key = load_key()
    used_api = False
    for name, text in CLIPS.items():
        dest = OUT / f"{name}.wav"
        if key:
            try:
                dest.write_bytes(synthesize(text, key))
                used_api = True
                print(f"wrote {dest.name} ({dest.stat().st_size} bytes)")
                continue
            except urllib.error.HTTPError as e:
                print(f"cartesia {e.code} for {name}; writing silence", file=sys.stderr)
            except Exception as e:
                print(f"cartesia failed for {name}: {type(e).__name__}; writing silence", file=sys.stderr)
        if not dest.exists() or dest.stat().st_size < 64:
            silence_wav(dest)
            print(f"wrote silence {dest.name}")
    if used_api:
        print("generated with Cartesia sonic-3 (key not logged)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
