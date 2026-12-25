"""Procedural SFX generator for 004-match3.

Synthesizes the match-3 candy-juice sound set with numpy only (no external
audio deps) and writes 16-bit PCM 44100 Hz stereo WAV files into
assets/audio/sfx/. Every file is peak-normalized to -3 dBFS, gets a short
fade-in/out (no clicks) and is checked for clipping before writing.

Usage:
    C:\\Python314\\python.exe tools\\gen_sfx.py [--out DIR] [--only NAME]
"""

from __future__ import annotations

import argparse
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
PEAK_DBFS = -3.0
PEAK_LIN = 10.0 ** (PEAK_DBFS / 20.0)
OUT_DIR = Path(__file__).resolve().parent.parent / "assets" / "audio" / "sfx"


# --------------------------------------------------------------- helpers ---

def t_axis(dur: float) -> np.ndarray:
    return np.arange(int(round(dur * SR)), dtype=np.float64) / SR


def env_exp(dur: float, tau: float, attack: float = 0.004) -> np.ndarray:
    """Exponential decay with a short raised-cosine attack (click-free)."""
    t = t_axis(dur)
    e = np.exp(-t / max(tau, 1e-4))
    if attack > 0.0:
        n_att = max(1, int(attack * SR))
        ramp = 0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, min(n_att, e.size)))
        e[: ramp.size] *= ramp
    return e


def sine_sweep(dur: float, f0: float, f1: float, curve: float = 1.0,
               phase0: float = 0.0) -> np.ndarray:
    """Sine with a smooth (curve-shaped) exponential frequency sweep."""
    t = t_axis(dur)
    if dur <= 0.0:
        return np.zeros(0)
    u = t / dur
    f = f0 * (f1 / f0) ** (u ** curve)
    ph = 2.0 * np.pi * np.cumsum(f) / SR + phase0
    return np.sin(ph)


def noise(dur: float, rng: np.random.Generator) -> np.ndarray:
    return rng.standard_normal(int(round(dur * SR)))


def fft_filter(x: np.ndarray, lo: float | None = None, hi: float | None = None,
               width_oct: float = 0.5) -> np.ndarray:
    """Smooth band mask in the frequency domain (one-shot, no state)."""
    n = x.size
    if n == 0:
        return x
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    f[0] = 1e-6
    gain = np.ones_like(f)
    if lo is not None and lo > 0.0:
        gain *= 1.0 / (1.0 + (lo / f) ** (2.0 / width_oct * 4.0))
    if hi is not None and hi > 0.0:
        gain *= 1.0 / (1.0 + (f / hi) ** (2.0 / width_oct * 4.0))
    return np.fft.irfft(spec * gain, n)


def resample_sweep(x: np.ndarray, rate0: float, rate1: float,
                   out_n: int) -> np.ndarray:
    """Variable-rate read of x: sweeps the noise spectral centre."""
    src = np.arange(out_n, dtype=np.float64)
    u = src / max(1.0, float(out_n - 1))
    rate = rate0 * (rate1 / rate0) ** u
    idx = np.cumsum(rate)
    idx = np.clip(idx, 0.0, x.size - 1.001)
    return np.interp(idx, np.arange(x.size, dtype=np.float64), x)


def sat(x: np.ndarray, drive: float = 1.6) -> np.ndarray:
    """Soft-clip saturation for boom/thud body (bounded, never clips)."""
    return np.tanh(x * drive) / np.tanh(drive)


def mix_at(dst: np.ndarray, src: np.ndarray, start: float, gain: float = 1.0) -> None:
    i0 = int(round(start * SR))
    if i0 >= dst.size:
        return
    n = min(src.size, dst.size - i0)
    dst[i0:i0 + n] += src[:n] * gain


def reverb_tail(x: np.ndarray, dur: float, taps=(0.031, 0.047, 0.071),
                decay: float = 0.35) -> np.ndarray:
    """Cheap diffuse tail: a few delayed, low-passed copies (no node cost)."""
    out = np.zeros(int(round(dur * SR)))
    out[: min(out.size, x.size)] += x[: out.size]
    for i, d in enumerate(taps):
        g = decay ** (i + 1)
        copy = fft_filter(x, hi=5200.0, width_oct=1.5) * g
        mix_at(out, copy, d)
    return out


def pan_stereo(mono: np.ndarray, pan: float | np.ndarray = 0.0) -> np.ndarray:
    """Equal-power pan; `pan` in -1 (left) .. +1 (right), scalar or array."""
    p = np.asarray(pan, dtype=np.float64)
    if p.ndim == 0:
        p = np.full(mono.size, float(p))
    p = np.clip(p[: mono.size], -1.0, 1.0)
    ang = (p + 1.0) * 0.25 * np.pi
    left = mono * np.cos(ang)
    right = mono * np.sin(ang)
    return np.stack([left, right], axis=1)


def finalize(stereo: np.ndarray, peak_db: float = PEAK_DBFS,
             fade_in: float = 0.003, fade_out: float = 0.02) -> np.ndarray:
    """DC-block, fades, normalize to `peak_db` dBFS; guaranteed no clip."""
    x = stereo - np.mean(stereo, axis=0, keepdims=True)
    n = x.shape[0]
    n_in = min(n, max(1, int(fade_in * SR)))
    n_out = min(n, max(1, int(fade_out * SR)))
    if n_in > 1:
        x[:n_in] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, n_in)))[:, None]
    if n_out > 1:
        x[-n_out:] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, n_out)))[:, None]
    peak = float(np.max(np.abs(x)))
    if peak > 1e-9:
        x *= (10.0 ** (peak_db / 20.0)) / peak
    return np.clip(x, -1.0, 1.0)


def write_wav(path: Path, stereo: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.round(np.clip(stereo, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ---------------------------------------------------------------- voices ---

def v_match_3(rng: np.random.Generator) -> np.ndarray:
    """0.18 s pop/pluck: fast downward pitch blip + tiny click."""
    dur = 0.18
    body = sine_sweep(dur, 920.0, 430.0, curve=0.55) * env_exp(dur, 0.045)
    harm = sine_sweep(dur, 1840.0, 860.0, curve=0.55) * env_exp(dur, 0.022) * 0.30
    click = fft_filter(noise(dur, rng), lo=2500.0, hi=9000.0) * env_exp(dur, 0.006, 0.0005) * 0.5
    return pan_stereo(body + harm + click, 0.0)


def v_match_4(rng: np.random.Generator) -> np.ndarray:
    """0.35 s rising sparkle + zap."""
    dur = 0.35
    out = np.zeros(int(round(dur * SR)))
    swp = sine_sweep(0.26, 520.0, 1900.0, curve=0.8) * env_exp(0.26, 0.14, 0.006)
    mix_at(out, swp, 0.0, 0.7)
    mix_at(out, sine_sweep(0.26, 1040.0, 3800.0, curve=0.8) * env_exp(0.26, 0.07, 0.004), 0.0, 0.25)
    zap = fft_filter(noise(0.16, rng), lo=2800.0, hi=11000.0) * env_exp(0.16, 0.035, 0.001)
    mix_at(out, zap, 0.05, 0.55)
    for i, f in enumerate((2637.0, 3136.0, 3951.0)):
        p = sine_sweep(0.11, f, f * 1.01) * env_exp(0.11, 0.03, 0.002)
        mix_at(out, p, 0.12 + i * 0.035, 0.22)
    return pan_stereo(reverb_tail(out, dur, decay=0.3), 0.0)


def v_match_t(rng: np.random.Generator) -> np.ndarray:
    """0.45 s deeper boom charge: low drop + rising whine + thump."""
    dur = 0.45
    out = np.zeros(int(round(dur * SR)))
    boom = sat(sine_sweep(0.45, 130.0, 42.0, curve=0.7) * env_exp(0.45, 0.16, 0.006), 1.8)
    mix_at(out, boom, 0.0, 1.0)
    whine = sine_sweep(0.45, 180.0, 620.0, curve=1.6) * env_exp(0.45, 0.30, 0.03)
    mix_at(out, whine, 0.0, 0.30)
    thump = fft_filter(noise(0.22, rng), lo=60.0, hi=420.0, width_oct=0.8) * env_exp(0.22, 0.05, 0.002)
    mix_at(out, thump, 0.0, 0.5)
    crunch = fft_filter(noise(0.20, rng), lo=1800.0, hi=6500.0) * env_exp(0.20, 0.045, 0.002)
    mix_at(out, crunch, 0.20, 0.22)
    return pan_stereo(reverb_tail(out, dur, decay=0.25), 0.0)


def v_match_5(rng: np.random.Generator) -> np.ndarray:
    """0.6 s magical shimmer arpeggio (C major add9 rising)."""
    dur = 0.6
    out = np.zeros(int(round(dur * SR)))
    notes = (523.25, 659.25, 783.99, 987.77, 1174.66, 1567.98)
    for i, f in enumerate(notes):
        d = dur - i * 0.055
        if d <= 0.02:
            continue
        tone = (sine_sweep(d, f, f) * env_exp(d, 0.16, 0.004)
                + sine_sweep(d, f * 2.0, f * 2.0) * env_exp(d, 0.07, 0.003) * 0.25
                + sine_sweep(d, f * 3.0, f * 3.0) * env_exp(d, 0.035, 0.002) * 0.10)
        mix_at(out, tone, i * 0.055, 0.55 - 0.05 * i)
    shimmer = fft_filter(noise(dur, rng), lo=5000.0, hi=13000.0)
    shimmer *= env_exp(dur, 0.22, 0.05) * (0.6 + 0.4 * np.sin(2 * np.pi * 17.0 * t_axis(dur)))
    out += shimmer * 0.16
    return pan_stereo(reverb_tail(out, dur, decay=0.32), 0.0)


def _whoosh(rng: np.random.Generator, dur: float, r0: float, r1: float,
            tone_f0: float, tone_f1: float) -> np.ndarray:
    n_src = int(SR * dur * 2.2)
    src = rng.standard_normal(n_src)
    swp = resample_sweep(src, r0, r1, int(SR * dur))
    swp = fft_filter(swp, lo=900.0, hi=9000.0, width_oct=1.0)
    t = t_axis(dur)
    amp = np.sin(np.pi * np.clip(t / dur, 0.0, 1.0)) ** 1.6
    swp *= amp
    zip_tone = sine_sweep(dur, tone_f0, tone_f1, curve=0.8) * amp * 0.35
    return swp * 0.85 + zip_tone


def v_stripe_h(rng: np.random.Generator) -> np.ndarray:
    """0.4 s horizontal zap: pan sweeps left -> right."""
    dur = 0.4
    sig = _whoosh(rng, dur, 0.45, 2.6, 700.0, 3200.0)
    pan = np.linspace(-0.85, 0.85, sig.size)
    return pan_stereo(reverb_tail(sig, dur, decay=0.22), pan)


def v_stripe_v(rng: np.random.Generator) -> np.ndarray:
    """0.4 s vertical zip: centre-panned, lower and rounder sweep."""
    dur = 0.4
    sig = _whoosh(rng, dur, 0.40, 2.0, 420.0, 2100.0)
    sig += fft_filter(noise(dur, rng), lo=120.0, hi=500.0) * env_exp(dur, 0.10, 0.02) * 0.30
    return pan_stereo(reverb_tail(sig, dur, decay=0.22), 0.0)


def v_bomb(rng: np.random.Generator) -> np.ndarray:
    """0.7 s bass boom + noise burst with decay."""
    dur = 0.7
    out = np.zeros(int(round(dur * SR)))
    sub = sat(sine_sweep(dur, 150.0, 38.0, curve=0.45) * env_exp(dur, 0.22, 0.004), 2.2)
    mix_at(out, sub, 0.0, 1.0)
    burst = fft_filter(noise(0.55, rng), lo=50.0, hi=900.0, width_oct=0.7)
    burst *= env_exp(0.55, 0.11, 0.002)
    mix_at(out, burst, 0.0, 0.85)
    crack = fft_filter(noise(0.14, rng), lo=2200.0, hi=10000.0) * env_exp(0.14, 0.022, 0.0005)
    mix_at(out, crack, 0.0, 0.45)
    # secondary rubble crackle
    for i, st in enumerate((0.09, 0.17, 0.26)):
        c = fft_filter(noise(0.09, rng), lo=900.0, hi=5000.0) * env_exp(0.09, 0.02, 0.001)
        mix_at(out, c, st, 0.18 - 0.04 * i)
    return pan_stereo(reverb_tail(out, dur, taps=(0.043, 0.067, 0.099), decay=0.3), 0.0)


def v_rainbow(rng: np.random.Generator) -> np.ndarray:
    """0.9 s sweeping glitter arpeggio across the stereo field."""
    dur = 0.9
    out_l = np.zeros(int(round(dur * SR)))
    out_r = np.zeros(int(round(dur * SR)))
    scale = (392.0, 440.0, 493.88, 523.25, 587.33, 659.25, 739.99, 783.99,
             880.0, 987.77, 1046.5, 1174.66, 1318.51, 1567.98)
    step = dur / (len(scale) + 3.0)
    for i, f in enumerate(scale):
        start = i * step
        d = min(0.30, dur - start)
        if d <= 0.02:
            continue
        tone = (sine_sweep(d, f, f) * env_exp(d, 0.10, 0.003)
                + sine_sweep(d, f * 2.0, f * 2.0) * env_exp(d, 0.045, 0.002) * 0.35
                + sine_sweep(d, f * 4.0, f * 4.0) * env_exp(d, 0.02, 0.001) * 0.12)
        pan = np.linspace(-0.9, 0.9, len(scale))[i]
        g = 0.5 - 0.012 * i
        ang = (pan + 1.0) * 0.25 * np.pi
        mix_at(out_l, tone, start, g * np.cos(ang))
        mix_at(out_r, tone, start, g * np.sin(ang))
    # glitter glissando wash on top
    t = t_axis(dur)
    wash = resample_sweep(rng.standard_normal(int(SR * dur * 2.0)), 0.8, 3.2, t.size)
    wash = fft_filter(wash, lo=3500.0, hi=14000.0) * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 1.5
    out_l += wash * 0.16
    out_r += wash * 0.16
    st = np.stack([out_l, out_r], axis=1)
    st[:, 0] = reverb_tail(st[:, 0], dur, taps=(0.037, 0.059, 0.083), decay=0.3)
    st[:, 1] = reverb_tail(st[:, 1], dur, taps=(0.041, 0.061, 0.089), decay=0.3)
    return st


def v_chain(rng: np.random.Generator) -> np.ndarray:
    """0.4 s punchy rising three-step blip."""
    dur = 0.4
    out = np.zeros(int(round(dur * SR)))
    steps = (620.0, 830.0, 1100.0)
    for i, f in enumerate(steps):
        d = 0.15
        tone = (sine_sweep(d, f, f * 1.22, curve=0.7) * env_exp(d, 0.05, 0.002)
                + sine_sweep(d, f * 2.0, f * 2.44, curve=0.7) * env_exp(d, 0.025, 0.001) * 0.35)
        tone = sat(tone, 1.3)
        mix_at(out, tone, i * 0.085, 0.7 + 0.1 * i)
        click = fft_filter(noise(0.03, rng), lo=3000.0, hi=9000.0) * env_exp(0.03, 0.004, 0.0003)
        mix_at(out, click, i * 0.085, 0.25)
    return pan_stereo(reverb_tail(out, dur, decay=0.18), 0.0)


def v_special_create(rng: np.random.Generator) -> np.ndarray:
    """0.4 s bright sparkle chime (bell-like inharmonic partials)."""
    dur = 0.4
    out = np.zeros(int(round(dur * SR)))
    base = 1318.51  # E6
    partials = ((1.0, 1.00, 0.14), (2.01, 0.42, 0.09), (3.03, 0.22, 0.05),
                (4.72, 0.16, 0.035), (5.41, 0.10, 0.03))
    for mult, amp, tau in partials:
        d = min(dur, tau * 6.0 + 0.02)
        tone = sine_sweep(d, base * mult, base * mult) * env_exp(d, tau, 0.002) * amp
        mix_at(out, tone, 0.0, 1.0)
    for i, f in enumerate((1975.5, 2637.0, 3322.0)):
        p = sine_sweep(0.10, f, f) * env_exp(0.10, 0.03, 0.002) * 0.22
        mix_at(out, p, 0.05 + i * 0.045, 1.0)
    sh = fft_filter(noise(dur, rng), lo=6000.0, hi=15000.0) * env_exp(dur, 0.07, 0.004)
    out += sh * 0.20
    return pan_stereo(reverb_tail(out, dur, taps=(0.029, 0.049, 0.073), decay=0.34), 0.0)


def v_swap(rng: np.random.Generator) -> np.ndarray:
    """0.12 s soft click/whoosh."""
    dur = 0.12
    click = fft_filter(noise(dur, rng), lo=1200.0, hi=6000.0) * env_exp(dur, 0.010, 0.0008) * 0.55
    swp = resample_sweep(rng.standard_normal(int(SR * dur * 2.5)), 1.9, 0.7, int(SR * dur))
    swp = fft_filter(swp, lo=500.0, hi=4500.0) * env_exp(dur, 0.030, 0.002) * 0.7
    blip = sine_sweep(dur, 760.0, 520.0, curve=0.6) * env_exp(dur, 0.018, 0.001) * 0.35
    sig = click + swp + blip
    pan = np.linspace(-0.25, 0.25, sig.size)
    return pan_stereo(sig, pan)


def v_invalid(rng: np.random.Generator) -> np.ndarray:
    """0.15 s soft descending thud (muted, never harsh)."""
    dur = 0.15
    body = sine_sweep(dur, 190.0, 104.0, curve=0.6) * env_exp(dur, 0.045, 0.008)
    body = fft_filter(body, hi=600.0, width_oct=1.2)
    sub = fft_filter(noise(dur, rng), lo=50.0, hi=240.0) * env_exp(dur, 0.030, 0.006) * 0.35
    sig = body * 0.9 + sub
    return pan_stereo(sig, 0.0)


def v_level_clear(rng: np.random.Generator) -> np.ndarray:
    """0.9 s triumphant level-clear fanfare: rising major arpeggio + sparkle."""
    dur = 0.9
    out = np.zeros(int(round(dur * SR)))
    # C5 E5 G5 C6 arpeggio, bell-ish partials, staggered.
    notes = (523.25, 659.25, 783.99, 1046.50)
    for i, f in enumerate(notes):
        start = i * 0.11
        d = min(dur - start, 0.55)
        tone = (sine_sweep(d, f, f) * env_exp(d, 0.16, 0.004)
                + sine_sweep(d, f * 2.0, f * 2.0) * env_exp(d, 0.07, 0.002) * 0.30)
        tone = sat(tone, 1.2)
        mix_at(out, tone, start, 0.62)
    # Final chord shimmer.
    for f in (1046.50, 1318.51, 1567.98):
        d = 0.45
        tone = sine_sweep(d, f, f) * env_exp(d, 0.13, 0.003) * 0.22
        mix_at(out, tone, 0.44, 1.0)
    sh = fft_filter(noise(dur, rng), lo=5000.0, hi=14000.0) * env_exp(dur, 0.10, 0.004)
    out += sh * 0.16
    return pan_stereo(reverb_tail(out, dur, taps=(0.031, 0.047, 0.071), decay=0.30), 0.0)


def v_star(rng: np.random.Generator) -> np.ndarray:
    """0.30 s single star chime (higher, brighter than special_create)."""
    dur = 0.30
    out = np.zeros(int(round(dur * SR)))
    base = 1760.0  # A6
    partials = ((1.0, 1.00, 0.10), (2.02, 0.38, 0.06), (3.05, 0.18, 0.035))
    for mult, amp, tau in partials:
        d = min(dur, tau * 6.0 + 0.02)
        tone = sine_sweep(d, base * mult, base * mult) * env_exp(d, tau, 0.002) * amp
        mix_at(out, tone, 0.0, 1.0)
    ping = sine_sweep(0.08, base * 1.5, base * 1.5) * env_exp(0.08, 0.025, 0.002) * 0.25
    mix_at(out, ping, 0.06, 1.0)
    sh = fft_filter(noise(dur, rng), lo=7000.0, hi=16000.0) * env_exp(dur, 0.05, 0.003)
    out += sh * 0.18
    return pan_stereo(reverb_tail(out, dur, taps=(0.029, 0.049, 0.073), decay=0.26), 0.0)


VOICES = {
    "match_3": (v_match_3, 0.18),
    "match_4": (v_match_4, 0.35),
    "match_t": (v_match_t, 0.45),
    "match_5": (v_match_5, 0.60),
    "stripe_h": (v_stripe_h, 0.40),
    "stripe_v": (v_stripe_v, 0.40),
    "bomb": (v_bomb, 0.70),
    "rainbow": (v_rainbow, 0.90),
    "chain": (v_chain, 0.40),
    "special_create": (v_special_create, 0.40),
    "swap": (v_swap, 0.12),
    "invalid": (v_invalid, 0.15),
    "level_clear": (v_level_clear, 0.90),
    "star": (v_star, 0.30),
}


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate 004-match3 SFX WAVs")
    ap.add_argument("--out", default=str(OUT_DIR), help="output directory")
    ap.add_argument("--only", default="", help="comma-separated names to render")
    args = ap.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    wanted = [s.strip() for s in args.only.split(",") if s.strip()]
    names = wanted or list(VOICES.keys())

    rng = np.random.default_rng(20261224)
    print(f"SFX target dir: {out_dir}")
    print(f"{'file':<22}{'dur(s)':>8}{'peak(dBFS)':>12}{'rms(dBFS)':>11}{'channels':>10}")
    for name in names:
        if name not in VOICES:
            print(f"  !! unknown voice: {name}")
            return 2
        fn, want_dur = VOICES[name]
        stereo = finalize(fn(rng))
        path = out_dir / f"{name}.wav"
        write_wav(path, stereo)
        dur = stereo.shape[0] / SR
        peak = float(np.max(np.abs(stereo)))
        rms = float(np.sqrt(np.mean(stereo ** 2)))
        peak_db = 20.0 * np.log10(max(peak, 1e-9))
        rms_db = 20.0 * np.log10(max(rms, 1e-9))
        clipped = int(np.sum(np.abs(stereo) >= 0.9999))
        print(f"{path.name:<22}{dur:>8.3f}{peak_db:>12.2f}{rms_db:>11.2f}"
              f"{'stereo':>10}  target={want_dur:.2f}s clipped={clipped}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
