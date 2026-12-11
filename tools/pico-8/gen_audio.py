#!/usr/bin/env python3
"""
Generates the DarkPlaces looped waveform and wavetable basis WAV files, plus
the Game Boy weapon UI and combat sounds.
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


def tracker_organ(t):
    # A quieter triangle-shaped crest occupies the first half of the cycle.
    if t < 0.5:
        return (4.0 / 3.0) * (1.0 - abs(4.0 * t - 1.0)) - 1.0
    return 1.0 - abs(8.0 * t - 6.0)


def tracker_waves():
    # Relative levels, duty cycle and organ slopes measured in Education 0.2.7.
    return (
        gen_periodic(p8_triangle),
        gen_periodic(p8_tilted_saw),
        gen_periodic(lambda t: 2 * ((t + 0.5) % 1) - 1, amp=0.40 * 2 / 3),
        gen_periodic(lambda t: 1 if t < 0.5 else -1, amp=0.20),
        gen_periodic(lambda t: 1 if t < 0.3125 else -1, amp=0.20),
        gen_periodic(tracker_organ, amp=0.40 * 2 / 3),
        p8_noise(),
        p8_phaser(),
    )


def wavetable_basis():
    # Choose the largest cycle that the engine can traverse at less than one
    # source sample per mixer sample. The four phases encode signed coefficients.
    amp = 0.40 * 4 / 3
    for points in (32, 16, 8, 4):
        for name, trig, polarity in (
            ('cos', math.cos, 1), ('negcos', math.cos, -1),
            ('sin', math.sin, 1), ('negsin', math.sin, -1),
        ):
            cycle = [amp * polarity * trig(2 * math.pi * i / points) for i in range(points)]
            yield f'{name}{points}', cycle * 8
    yield 'dc', [amp] * 32
    yield 'negdc', [-amp] * 32


def dampen_loop(samples, cutoff):
    decay = math.exp(-2 * math.pi * cutoff / SR)
    value = 0
    # Prime the filter with the preceding period so the loop has no seam.
    for sample in samples:
        value = decay * value + (1 - decay) * sample
    result = []
    for sample in samples:
        value = decay * value + (1 - decay) * sample
        result.append(value)
    return result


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

    tracker = tracker_waves()
    waves = [(f'w{i}.wav', data, SR) for i, data in enumerate(tracker)]
    for level, cutoff in enumerate((2450, 1020), 1):
        waves.extend((f'w{i}d{level}.wav', dampen_loop(data, cutoff), SR) for i, data in enumerate(tracker))
    waves += [(f'{name}.wav', data, 22050) for name, data in wavetable_basis()]
    for name, data, rate in waves:
        p = os.path.join(p8_dir, name)
        write_wav(p, data, rate, loop=True)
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
