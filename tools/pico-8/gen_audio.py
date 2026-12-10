#!/usr/bin/env python3
"""
Synthesizes authentic PICO-8 looped waveform WAV files (w0..w7) with RIFF `smpl`
loop chunks for DarkPlaces `sound7` pitch-shifted chiptune playback, plus
Gameboy weapon UI/combat sound effects.
"""
import math
import os
import struct

SR = 44100
BASE_FREQ = 261.6255653005986  # PICO-8 pitch 24 (C2 in PICO-8, C4 in MIDI)


def write_wav(path, samples, sample_rate=SR, loop=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = bytearray()
    for s in samples:
        v = max(-1.0, min(1.0, s))
        pcm += struct.pack('<h', int(round(v * 32767.0)))

    fmt_chunk = struct.pack('<4sIHHIIHH', b'fmt ', 16, 1, 1, sample_rate, sample_rate * 2, 2, 16)
    data_chunk = struct.pack('<4sI', b'data', len(pcm)) + bytes(pcm)

    extra = b''
    if loop:
        # Quake / DarkPlaces snd_wav.c reads RIFF 'cue ' chunk (loopstart = sample 0)
        cue_body = struct.pack('<I' + 'II4sIII', 1, 1, 0, b'data', 0, 0, 0)
        extra = struct.pack('<4sI', b'cue ', len(cue_body)) + cue_body

    body = b'WAVE' + fmt_chunk + extra + data_chunk
    riff = struct.pack('<4sI', b'RIFF', len(body)) + body
    with open(path, 'wb') as f:
        f.write(riff)


def gen_periodic(wave_fn, periods=64, amp=0.40):
    n = round(SR * periods / BASE_FREQ)
    out = []
    for i in range(n):
        t = (i * periods / n) % 1.0
        out.append(wave_fn(t) * amp)
    return out


def p8_triangle(t):
    # PICO-8 triangle phase-shifted to start cleanly at 0.0 zero-crossing
    ts = (t + 0.25) % 1.0
    return 1.0 - abs(4.0 * ts - 2.0)


def p8_tilted_saw(t):
    # PICO-8 tilted saw phase-shifted to start at 0.0 zero-crossing
    a = 0.875
    ts = (t + a * 0.5) % 1.0
    if ts < a:
        return (2.0 * ts / a) - 1.0
    return 1.0 - 2.0 * (ts - a) / (1.0 - a)


def p8_saw(t):
    # Sawtooth phase-shifted to 0.0 zero-crossing with gentle anti-aliasing ramp at wrap
    ts = (t + 0.5) % 1.0
    if ts > 0.985:
        return (1.0 - (ts - 0.985) / 0.015) * 2.0 - 1.0
    return 2.0 * ts - 1.0


def p8_square(t):
    # Band-softened square starting at 0.0 zero-crossing
    if t < 0.015:
        return t / 0.015
    if t < 0.485:
        return 1.0
    if t < 0.515:
        return 1.0 - 2.0 * (t - 0.485) / 0.03
    if t < 0.985:
        return -1.0
    return -1.0 + (t - 0.985) / 0.015


def p8_pulse(t):
    # Band-softened 31% pulse starting at 0.0 zero-crossing
    if t < 0.015:
        return t / 0.015
    if t < 0.30:
        return 1.0
    if t < 0.33:
        return 1.0 - 2.0 * (t - 0.30) / 0.03
    if t < 0.985:
        return -1.0
    return -1.0 + (t - 0.985) / 0.015


def p8_organ(t):
    # PICO-8 organ: triangle + half-amplitude octave triangle (zero-crossing aligned)
    t2 = (t * 2.0) % 1.0
    return (p8_triangle(t) * 0.65 + p8_triangle(t2) * 0.35)


def p8_noise():
    # PICO-8 brown/filtered LFSR noise, seamless 1-second loop
    n = SR
    state = 0x5A3C19
    prev = 0.0
    out = []
    for i in range(n):
        # Update LFSR every 4 samples for chunky retro grit at base pitch
        if i % 4 == 0:
            bit = ((state >> 0) ^ (state >> 2) ^ (state >> 3) ^ (state >> 5)) & 1
            state = (state >> 1) | (bit << 22)
            raw = ((state & 0xFF) / 127.5) - 1.0
            prev = prev * 0.45 + raw * 0.55
        out.append(prev * 0.40)
    # Crossfade ends slightly for click-free loop
    fade = 256
    for i in range(fade):
        a = i / fade
        out[n - fade + i] = out[n - fade + i] * (1.0 - a) + out[i] * a
    return out


def p8_phaser():
    # PICO-8 phaser: two slightly detuned zero-crossing triangles (exact seamless loop)
    periods = 128
    n = round(SR * periods / BASE_FREQ)
    out = []
    for i in range(n):
        t1 = (i * periods / n) % 1.0
        t2 = (i * (periods - 1) / n) % 1.0
        out.append((p8_triangle(t1) * 0.6 + p8_triangle(t2) * 0.4) * 0.40)
    return out


def gen_poweron():
    # Classic handheld two-note rising "ba-ding!" chime (B5 -> B6)
    dur = 0.55
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        if t < 0.095:
            freq = 987.77  # B5
            env = math.exp(-t * 10.0) * min(1.0, t / 0.004)
            s = (p8_square((t * freq) % 1.0) * 0.5 + math.sin(2 * math.pi * freq * t) * 0.5)
        else:
            dt = t - 0.095
            freq = 1975.53  # B6
            env = math.exp(-dt * 7.5) * min(1.0, dt / 0.004)
            s = (p8_square((dt * freq) % 1.0) * 0.35 + math.sin(2 * math.pi * freq * dt) * 0.65)
        out.append(s * env * 0.45)
    return out


def gen_blip():
    dur = 0.055
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        freq = 660.0 + t * 2400.0
        env = math.exp(-t * 40.0) * min(1.0, t / 0.002)
        out.append(p8_pulse((t * freq) % 1.0) * env * 0.35)
    return out


def gen_cart_launch():
    # Fiery cartridge launch: pitch-drop whoosh + noise burst
    dur = 0.28
    n = int(SR * dur)
    state = 0x13579B
    out = []
    for i in range(n):
        t = i / SR
        bit = ((state >> 0) ^ (state >> 2) ^ (state >> 5)) & 1
        state = (state >> 1) | (bit << 20)
        noise = ((state & 0xFF) / 127.5) - 1.0
        freq = 520.0 * math.exp(-t * 7.5) + 90.0
        tone = p8_tilted_saw((t * freq) % 1.0)
        env = math.exp(-t * 9.0) * min(1.0, t / 0.005)
        out.append((tone * 0.45 + noise * 0.55) * env * 0.6)
    return out


def gen_cart_hit():
    # Fiery explosion crunch + chiptune shatter
    dur = 0.36
    n = int(SR * dur)
    state = 0x2468AC
    prev = 0.0
    out = []
    for i in range(n):
        t = i / SR
        if i % 3 == 0:
            bit = ((state >> 0) ^ (state >> 3) ^ (state >> 7)) & 1
            state = (state >> 1) | (bit << 21)
            raw = ((state & 0xFF) / 127.5) - 1.0
            prev = prev * 0.35 + raw * 0.65
        freq = 220.0 * math.exp(-t * 10.0) + 55.0
        boom = math.sin(2.0 * math.pi * freq * t)
        env = math.exp(-t * 7.5) * min(1.0, t / 0.003)
        out.append((prev * 0.65 + boom * 0.35) * env * 0.65)
    return out


def main():
    root = os.path.join(os.path.dirname(__file__), '..', '..', 'assets', 'gameboy', 'sound')
    p8_dir = os.path.join(root, 'p8')
    wep_dir = os.path.join(root, 'weapons')

    waves = [
        ('w0.wav', gen_periodic(p8_triangle)),
        ('w1.wav', gen_periodic(p8_tilted_saw)),
        ('w2.wav', gen_periodic(p8_saw)),
        ('w3.wav', gen_periodic(p8_square)),
        ('w4.wav', gen_periodic(p8_pulse)),
        ('w5.wav', gen_periodic(p8_organ)),
        ('w6.wav', p8_noise()),
        ('w7.wav', p8_phaser()),
    ]
    for name, data in waves:
        p = os.path.join(p8_dir, name)
        write_wav(p, data, SR, loop=True)
        print(f'wrote {p} ({len(data)} samples, looped)')

    sfx_files = [
        ('gameboy_poweron.wav', gen_poweron()),
        ('gameboy_blip.wav', gen_blip()),
        ('gameboy_cart_launch.wav', gen_cart_launch()),
        ('gameboy_cart_hit.wav', gen_cart_hit()),
    ]
    for name, data in sfx_files:
        p = os.path.join(wep_dir, name)
        write_wav(p, data, SR, loop=False)
        print(f'wrote {p} ({len(data)} samples)')


if __name__ == '__main__':
    main()
