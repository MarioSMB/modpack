#!/usr/bin/env python3
"""
Repeatable live-PCM audio verification for PICO-8 SFX filters, wavetable detune,
4-voice polyphonic reverb, and hardware audio registers (0x5f40..0x5f43, 0x5f2f).

Runs tools/pico-8/carts/audio-filters.p8 in:
  1. Lexaloffle PICO-8 Education Edition 0.2.7 (22.05 kHz WAV via education-runner.cjs --audio)
  2. Real DarkPlaces Game Boy client (44.1 kHz AVI PCM via cl_capturevideo 1, AVI deleted immediately)

Usage:
  python tools/pico-8/verify-audio-pcm.py \
      --bundle <path-to-pico8_edu_0207.js> \
      --dp <path-to-darkplaces-sdl.exe> \
      --basedir <path-to-Vortex-Base> \
      --build <path-to-build-dir> \
      --workdir <temp-scratch-dir>
"""
import argparse
import json
import math
import re
import shutil
import struct
import subprocess
import sys
import wave
from pathlib import Path

ACTIVE_NAMES = [
    "w0_clean", "w0_buzz", "w6_noiz", "w2_detune2",
    "wt_detune2", "reverb2_arp", "hw_half_pitch", "hw_dampen2",
]


def rms(samples):
    if not samples:
        return 0.0
    return math.sqrt(sum(s * s for s in samples) / len(samples))


def goertzel_mag(samples, sr, freq):
    n = len(samples)
    if n == 0:
        return 0.0
    w = 2.0 * math.pi * freq / sr
    coeff = 2.0 * math.cos(w)
    s0 = s1 = s2 = 0.0
    for x in samples:
        s0 = x + coeff * s1 - s2
        s2 = s1
        s1 = s0
    re = s1 - s2 * math.cos(w)
    im = s2 * math.sin(w)
    return 2.0 * math.hypot(re, im) / n


def band_peak(samples, sr, f_center, half_width=6.0, step=1.0):
    best_f, best_m = f_center, -1.0
    f = f_center - half_width
    while f <= f_center + half_width + 1e-6:
        m = goertzel_mag(samples, sr, f)
        if m > best_m:
            best_m = m
            best_f = f
        f += step
    return best_f, best_m


def dom_freq(samples, sr, fmin=90, fmax=900, step=2):
    best_f, best_m = 0, -1.0
    for f in range(fmin, fmax + 1, step):
        m = goertzel_mag(samples, sr, f)
        if m > best_m:
            best_m = m
            best_f = f
    return best_f, best_m


def extract_avi_pcm_mono(avi_path):
    """Extract 16-bit PCM from DarkPlaces uncompressed AVI '01wb' chunks (downmixed to mono)."""
    data = avi_path.read_bytes()
    sr = 44100
    nch = 2
    pos = 0
    pcm_chunks = []
    size = len(data)
    while pos + 8 <= size:
        cid = data[pos:pos + 4]
        clen = struct.unpack_from("<I", data, pos + 4)[0]
        if cid in (b"RIFF", b"LIST"):
            pos += 12
            continue
        payload_start = pos + 8
        payload_end = min(size, payload_start + clen)
        if cid == b"strf" and clen >= 16:
            wfmt = struct.unpack_from("<HHIIHH", data, payload_start)
            if wfmt[0] == 1 and wfmt[1] in (1, 2) and wfmt[2] in (22050, 44100, 48000):
                nch = wfmt[1]
                sr = wfmt[2]
        elif cid == b"01wb":
            pcm_chunks.append(data[payload_start:payload_end])
        pos = payload_start + clen + (clen & 1)
    raw = b"".join(pcm_chunks)
    total = len(raw) // 2
    vals = struct.unpack(f"<{total}h", raw[: total * 2])
    if nch == 2:
        mono = [(vals[i] + vals[i + 1]) * 0.5 for i in range(0, len(vals) - 1, 2)]
    else:
        mono = list(vals)
    return sr, mono


def find_bursts(samples, sr, thresh=220.0, min_gap_s=0.10, min_dur_s=0.12):
    """Segment audio into contiguous non-silent bursts separated by >= min_gap_s silence."""
    step = int(sr * 0.01)
    win = int(sr * 0.015)
    active = [rms(samples[i:i + win]) >= thresh for i in range(0, max(0, len(samples) - win), step)]
    bursts = []
    i = 0
    min_gap_bins = max(1, int(round(min_gap_s / 0.01)))
    min_dur_bins = max(1, int(round(min_dur_s / 0.01)))
    n = len(active)
    while i < n:
        if not active[i]:
            i += 1
            continue
        start = i
        quiet = 0
        end = i
        while i < n:
            if active[i]:
                end = i
                quiet = 0
            else:
                quiet += 1
                if quiet >= min_gap_bins:
                    break
            i += 1
        if end - start + 1 >= min_dur_bins:
            bursts.append((start * step, min(len(samples), (end + 1) * step + win)))
    return bursts


def run_education(repo_root, bundle, cart, workdir):
    wav_path = workdir / "edu_audio_filters.wav"
    cmd = ["node", str(repo_root / "tools/pico-8/education-runner.cjs"), str(bundle), str(cart), "--audio", str(wav_path)]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=True)
    pause_stat = ""
    for line in proc.stdout.splitlines():
        if "AF_PAUSE_STAT" in line:
            pause_stat = line.strip()
    with wave.open(str(wav_path), "rb") as wf:
        sr = wf.getframerate()
        nch = wf.getnchannels()
        raw = wf.readframes(wf.getnframes())
    vals = struct.unpack(f"<{len(raw)//2}h", raw)
    mono = list(vals[::nch])
    return sr, mono, pause_stat


def run_darkplaces(dp_exe, basedir, build_dir, cart, workdir):
    prof = workdir / "dp_audio_filters"
    if prof.exists():
        shutil.rmtree(prof, ignore_errors=True)
    (prof / "data/p8").mkdir(parents=True, exist_ok=True)
    for fname in ("csprogs.dat", "progs.dat", "menu.dat", "zzz-gameboy-pico8.pk3"):
        shutil.copy2(build_dir / fname, prof / "data" / fname)
    shutil.copy2(cart, prof / "data/p8/audio-filters.p8")

    cfg = "\n".join([
        "vid_width 160",
        "vid_height 120",
        "vid_fullscreen 0",
        "bgmvolume 0",
        "mastervolume 1",
        "volume 1",
        "snd_ambient 0",
        "snd_speed 44100",
        "snd_channels 64",
        "cl_capturevideo_ogg 0",
        "cl_capturevideo_fps 60",
        "cl_capturevideo_nameformat dpaf",
        "map dance",
        'defer 14 "cmd spectate"',
        'defer 15 "cl_p8_muted 0; cl_p8_volume 1; cl_p8_default_cart conformance; cmd gameboy"',
        'defer 17 "cl_capturevideo 1; cl_cmd p8_load audio-filters"',
        'defer 26 "cl_capturevideo 0; quit"',
        "",
    ])
    (prof / "data/autoexec.cfg").write_text(cfg, encoding="ascii")
    proc = subprocess.Popen([
        str(dp_exe), "-xonotic", "-basedir", str(basedir), "-userdir", str(prof), "-condebug"
    ])
    try:
        proc.wait(timeout=45)
    except subprocess.TimeoutExpired:
        proc.kill()
        raise RuntimeError("DarkPlaces audio capture timed out")

    log_text = (prof / "data/qconsole.log").read_text(encoding="utf-8", errors="replace")
    pause_stat = ""
    for line in log_text.splitlines():
        if "AF_PAUSE_STAT" in line:
            pause_stat = line.strip()

    avis = sorted((prof / "data/video").glob("dpaf*.avi"))
    if not avis:
        raise RuntimeError(f"No DarkPlaces AVI captured under {prof / 'data/video'}")
    avi = avis[0]
    try:
        sr, mono = extract_avi_pcm_mono(avi)
    finally:
        for f in avis:
            f.unlink(missing_ok=True)
    return sr, mono, pause_stat


def analyze_bursts(sr, samples):
    bursts = find_bursts(samples, sr)
    if len(bursts) < len(ACTIVE_NAMES):
        raise RuntimeError(f"Expected {len(ACTIVE_NAMES)} audio bursts, found {len(bursts)}: {[(round(a/sr,2), round(b/sr,2)) for a,b in bursts]}")
    # Take the last 8 bursts (ignores any stray boot blip before Phase 0 silence)
    bursts = bursts[-len(ACTIVE_NAMES):]
    metrics = {}

    # Silence before burst 0 and after burst 7 (hw_pause_5f2f!)
    b0_start = bursts[0][0]
    sil_seg = samples[max(0, b0_start - int(sr * 0.30)): max(0, b0_start - int(sr * 0.05))]
    metrics["silence"] = {"rms": round(rms(sil_seg), 1)}

    b7_end = bursts[-1][1]
    pause_seg = samples[min(len(samples), b7_end + int(sr * 0.15)): min(len(samples), b7_end + int(sr * 0.55))]
    metrics["hw_pause_5f2f"] = {"rms": round(rms(pause_seg), 1)}

    for name, (s0, s1) in zip(ACTIVE_NAMES, bursts):
        dur_s = (s1 - s0) / sr
        margin = int(sr * 0.06)
        seg = samples[min(s1, s0 + margin): max(s0, s1 - margin)]
        info = {"rms": round(rms(seg), 1), "start_s": round(s0 / sr, 3), "dur_s": round(dur_s, 3)}
        if name in ("w0_clean", "w0_buzz", "w2_detune2", "wt_detune2", "hw_half_pitch", "hw_dampen2"):
            wseg = seg[:int(sr * 0.28)]
            df, _ = dom_freq(wseg, sr, 90, 900, 2)
            f0 = 130.81 if name == "hw_half_pitch" else 261.63
            _, h1 = band_peak(wseg, sr, f0, 5.0, 0.5)
            # Detune2 secondary voice sits at 1.9897*f0 (~520.6 Hz), so search +-6 Hz around 2*f0
            f2, h2 = band_peak(wseg, sr, f0 * 2.0, 6.0, 0.5)
            _, h3 = band_peak(wseg, sr, f0 * 3.0, 8.0, 1.0)
            _, h5 = band_peak(wseg, sr, f0 * 5.0, 10.0, 1.0)
            _, h7 = band_peak(wseg, sr, f0 * 7.0, 12.0, 1.0)
            info.update({
                "dom_hz": df,
                "h1": round(h1, 1),
                "h2_hz": round(f2, 1),
                "h2_ratio": round(h2 / max(1.0, h1), 3),
                "h3_ratio": round(h3 / max(1.0, h1), 3),
                "h5_ratio": round(h5 / max(1.0, h1), 3),
                "h7_ratio": round(h7 / max(1.0, h1), 3),
            })
        elif name == "reverb2_arp":
            # Dry 4-note arpeggio lasts 4 * 4 * 183 / 22050 = 132.8 ms.
            dry = samples[s0 + int(sr * 0.01): s0 + int(sr * 0.12)]
            tail = samples[s0 + int(sr * 0.16): s0 + int(sr * 0.28)]
            info.update({
                "dry_rms": round(rms(dry), 1),
                "tail_rms": round(rms(tail), 1),
                "tail_ratio": round(rms(tail) / max(1.0, rms(dry)), 3),
            })
        metrics[name] = info
    return metrics


def check_metrics(label, m, pause_stat):
    failures = []

    def req(name, cond, detail):
        if not cond:
            failures.append(f"{label}.{name}: {detail}")

    req("silence_quiet", m["silence"]["rms"] < 50.0, f"rms={m['silence']['rms']}")
    req("w0_clean_pitch", abs(m["w0_clean"]["dom_hz"] - 262) <= 6, f"dom={m['w0_clean']['dom_hz']}")
    req("w0_buzz_h2_boost",
        abs(m["w0_buzz"]["dom_hz"] - 262) <= 6 and m["w0_buzz"]["h2_ratio"] > m["w0_clean"]["h2_ratio"] * 8.0,
        f"buzz_h2={m['w0_buzz']['h2_ratio']} clean_h2={m['w0_clean']['h2_ratio']}")
    req("w6_noiz_active", m["w6_noiz"]["rms"] > 200.0, f"rms={m['w6_noiz']['rms']}")
    req("w2_detune2_octave",
        m["w2_detune2"]["h1"] > 100.0 and m["w2_detune2"]["h2_ratio"] > 0.40 and 516.0 <= m["w2_detune2"]["h2_hz"] <= 525.0,
        f"h1={m['w2_detune2']['h1']} h2_hz={m['w2_detune2']['h2_hz']} h2/h1={m['w2_detune2']['h2_ratio']}")
    req("wt_detune2_octave",
        m["wt_detune2"]["h1"] > 100.0 and m["wt_detune2"]["h2_ratio"] > 0.35 and m["wt_detune2"]["h3_ratio"] > 0.30,
        f"h1={m['wt_detune2']['h1']} h2_hz={m['wt_detune2']['h2_hz']} h2/h1={m['wt_detune2']['h2_ratio']} h3/h1={m['wt_detune2']['h3_ratio']}")
    req("reverb2_tail",
        m["reverb2_arp"]["dry_rms"] > 200.0 and m["reverb2_arp"]["tail_ratio"] > 0.15 and m["reverb2_arp"]["dur_s"] > 0.22,
        f"dry={m['reverb2_arp']['dry_rms']} tail={m['reverb2_arp']['tail_rms']} ratio={m['reverb2_arp']['tail_ratio']} dur={m['reverb2_arp']['dur_s']}")
    req("hw_half_pitch_131hz",
        abs(m["hw_half_pitch"]["dom_hz"] - 131) <= 6,
        f"dom={m['hw_half_pitch']['dom_hz']}")
    req("hw_dampen2_rolloff",
        abs(m["hw_dampen2"]["dom_hz"] - 262) <= 6 and m["hw_dampen2"]["h5_ratio"] < 0.16 and m["hw_dampen2"]["h7_ratio"] < 0.10,
        f"dom={m['hw_dampen2']['dom_hz']} h5/h1={m['hw_dampen2']['h5_ratio']} h7/h1={m['hw_dampen2']['h7_ratio']}")
    req("hw_pause_5f2f_silent",
        m["hw_pause_5f2f"]["rms"] < 50.0 and "sfx=7 note=0" in pause_stat,
        f"rms={m['hw_pause_5f2f']['rms']} stat='{pause_stat}'")
    return failures


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bundle", required=True)
    ap.add_argument("--dp", required=True)
    ap.add_argument("--basedir", required=True)
    ap.add_argument("--build", default="build/feat/gameboy-pico-weapon")
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--report", default="")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    cart = repo_root / "tools/pico-8/carts/audio-filters.p8"
    workdir = Path(args.workdir)
    workdir.mkdir(parents=True, exist_ok=True)

    edu_sr, edu_pcm, edu_pause = run_education(repo_root, Path(args.bundle), cart, workdir)
    edu_m = analyze_bursts(edu_sr, edu_pcm)

    dp_sr, dp_pcm, dp_pause = run_darkplaces(Path(args.dp), Path(args.basedir), Path(args.build), cart, workdir)
    dp_m = analyze_bursts(dp_sr, dp_pcm)

    failures = check_metrics("education", edu_m, edu_pause) + check_metrics("darkplaces", dp_m, dp_pause)
    summary = {
        "cart": str(cart.relative_to(repo_root)),
        "education": {"sr": edu_sr, "pause_stat": edu_pause, "phases": edu_m},
        "darkplaces": {"sr": dp_sr, "pause_stat": dp_pause, "phases": dp_m},
        "failures": failures,
    }
    if args.report:
        Path(args.report).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print(f"Education ({edu_sr} Hz) vs DarkPlaces ({dp_sr} Hz) audio-filters PCM comparison:")
    for name in ["silence"] + ACTIVE_NAMES + ["hw_pause_5f2f"]:
        print(f"  {name:14s} | EDU: {edu_m[name]} | DP: {dp_m[name]}")
    if failures:
        print("FAILURES:")
        for f in failures:
            print("  -", f)
        sys.exit(1)
    print("PASS: All 20 Education + DarkPlaces live-PCM audio-filter assertions passed (0 failures).")


if __name__ == "__main__":
    main()
