"""Satel-bediendeel pieppatronen (Integra gebruikershandleiding).

Inloop:  twee korte piepen elke seconde.
Uitloop: één lange piep elke 3 s; laatste 10 s snelle korte piepen;
         einde = één lange piep.
Uitschakelen / start inschakelen: drie korte piepen.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import wave

import numpy as np
from imageio_ffmpeg import get_ffmpeg_exe

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ASSET_DIR = os.path.join(ROOT, "assets", "sounds")
RAW_DIR = os.path.join(ROOT, "android", "app", "src", "main", "res", "raw")
SR = 44100
FREQ = 4100.0


def _tone(seconds: float) -> np.ndarray:
    n = int(round(seconds * SR))
    t = np.arange(n, dtype=np.float32) / SR
    # Vierkant-achtig, niet een dunne sinus. Zelfde grondtoon.
    wave_sq = np.tanh(6.0 * np.sin(2.0 * np.pi * FREQ * t))
    attack = int(0.004 * SR)
    release = int(0.018 * SR)
    env = np.ones(n, dtype=np.float32)
    if attack > 0:
        env[:attack] = np.linspace(0.0, 1.0, attack, dtype=np.float32)
    if release > 0 and release < n:
        env[-release:] *= np.linspace(1.0, 0.0, release, dtype=np.float32)
    return wave_sq * env * 0.9


def _silence(seconds: float) -> np.ndarray:
    return np.zeros(int(round(seconds * SR)), dtype=np.float32)


def _pad_to_period(clip: np.ndarray, period: float) -> np.ndarray:
    n = int(round(period * SR))
    out = np.zeros(n, dtype=np.float32)
    out[: min(len(clip), n)] = clip[:n]
    return out


def _entry_loop() -> np.ndarray:
    """2 short beeps every second (Satel entry delay)."""
    short = _tone(0.07)
    gap = _silence(0.07)
    pair = np.concatenate([short, gap, short])
    return _pad_to_period(pair, 1.0)


def _exit_slow_loop() -> np.ndarray:
    """1 long beep every 3 seconds (Satel exit delay > 10 s)."""
    return _pad_to_period(_tone(0.55), 3.0)


def _exit_fast_loop() -> np.ndarray:
    """Series of short beeps (Satel exit delay final 10 s)."""
    # Duidelijk sneller dan de 1×/3s lange piep van de vroege uitloop.
    return _pad_to_period(_tone(0.06), 0.16)


def _triple() -> np.ndarray:
    """3 short beeps — arm start / disarm / alarm clear."""
    beep = _tone(0.09)
    gap = _silence(0.09)
    return np.concatenate([beep, gap, beep, gap, beep])


def _double() -> np.ndarray:
    """Legacy / KNX ack (kept for callers that still use it)."""
    beep = _tone(0.09)
    gap = _silence(0.09)
    return np.concatenate([beep, gap, beep])


def _armed_end() -> np.ndarray:
    """Final long beep when exit delay ends (armed)."""
    return _tone(0.65)


def _write_wav(path: str, clip: np.ndarray) -> None:
    pcm = np.clip(clip, -1.0, 1.0)
    pcm = (pcm * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(pcm.tobytes())


def _mp3(wav_path: str, mp3_path: str) -> None:
    ffmpeg = get_ffmpeg_exe()
    subprocess.run(
        [
            ffmpeg,
            "-y",
            "-i",
            wav_path,
            "-codec:a",
            "libmp3lame",
            "-q:a",
            "2",
            mp3_path,
        ],
        check=True,
        capture_output=True,
    )


def main() -> None:
    os.makedirs(ASSET_DIR, exist_ok=True)
    os.makedirs(RAW_DIR, exist_ok=True)
    outputs = {
        # New dedicated entry pattern.
        "alarm_delay_entry.mp3": _entry_loop(),
        # slow/fast keep their filenames: exit phases (Android raw + assets).
        "alarm_delay_slow.mp3": _exit_slow_loop(),
        "alarm_delay_fast.mp3": _exit_fast_loop(),
        "alarm_ack_double.mp3": _double(),
        "alarm_ack_triple.mp3": _triple(),
        "alarm_armed_tone.mp3": _armed_end(),
    }
    tmp = os.path.join(ASSET_DIR, "_tmp.wav")
    for name, clip in outputs.items():
        _write_wav(tmp, clip)
        asset = os.path.join(ASSET_DIR, name)
        _mp3(tmp, asset)
        shutil.copy2(asset, os.path.join(RAW_DIR, name))
        print(f"{name} {len(clip) / SR:.3f}s")
    os.remove(tmp)


if __name__ == "__main__":
    main()
