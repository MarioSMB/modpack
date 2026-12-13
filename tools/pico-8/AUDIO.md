# PICO-8 audio playback

Each channel plays one sound effect (SFX). An instrument number from 8 through 15 selects SFX slot 0 through 7. The instrument runs at its own speed and loop range. Its pitch is transposed relative to C2 by the channel note, and the two volumes and effect envelopes multiply. Adjacent notes can sustain the instrument sequence. Effect 3 on a custom SFX note inverts the usual retrigger, while effect 3 on a built-in instrument drops the frequency. The Education Edition 0.2.7 capture also showed that an instrument continues through a zero-volume parent row when the note keeps the same pitch and instrument. [PICO-8 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html) · [Independent retrigger observations](https://www.lexaloffle.com/bbs/?tid=43506)

The music clock uses 183 samples at 22,050 Hz per tracker tick. The pattern length comes from the first enabled non-looping track, including a silent track, or 32 rows at the slowest track's speed when every enabled track loops. An all-disabled pattern ends the song. A pattern's stop or loop-back flag controls the transition, and the clock keeps running when a standalone sound occupies a music channel. The music track can resume at the current pattern position when that sound ends. The SFX editor's stored length sets the pattern clock and limits standalone playback. The explicit `sfx()` length measures elapsed notes, including loop iterations. [PICO-8 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html) · [Zepto-8 timing and effects source](https://github.com/samhocevar/zepto8/blob/master/src/pico8/sfx.cpp)

## Reproduce the checks

Stage `carts/audio-sequencer.p8` under `data/p8` and run `cl_cmd p8_load audio-sequencer`, then `cl_cmd p8_bench 360`. The console should report `audio-sequencer failures=0`. The same cart runs in the official player. The fixture checks sequencer state before playing a series of isolated capture segments for instruments 8 and 15, effects 1 through 5, and both arpeggios.

For a waveform comparison, record a normal Game Boy run with music and ambient sound muted. Match the console's capture markers to the recorded audio and measure pitch and peak level within each sustained segment. The Education Edition can provide signed 16-bit samples from its Web Audio callback at 22,050 Hz. DarkPlaces can record uncompressed audio with `cl_capturevideo_ogg 0`. The two runtimes use different output gain.

The Education Edition 0.2.7 and DarkPlaces runs both reported zero fixture failures. The instrument 15 capture produced approximately 262, 311, 370 and 440 Hz in both players. Both captures went silent for the muted parent row and resumed around 523 Hz. The instrument 8 capture also included the transposed peaks near 1,046 and 1,244 Hz, followed by silence at the end of the instrument. DarkPlaces passed the existing input-audio and register-storage carts, including creation and reload of saved cartridge data.

## Wavetable playback

An instrument with bit 7 set in its loop-start byte plays the first 64 bytes of its SFX slot as signed samples. The engine mixer reconstructs the waveform from up to 12 signed Fourier terms per voice. The client reads cartridge RAM at playback and rebuilds a slot's cached terms after an edit or reload. There are eight cache slots, six kilobytes of fixed oscillator WAVs and at most 48 active wavetable mixer channels. Stopping a voice, muting playback or switching cartridges releases its loops. No generated files are used during play.

Education 0.2.7 played speed-1 tables an octave lower than tables with speed 2 or higher. A sequenced instrument could select a wavetable. A second sequenced instrument reference selected its corresponding built-in instrument, including on a self-reference. The Game Boy also uses revised saw, square, pulse and organ loops and approximates both dampen settings. The built-in dampen variants use a fixed filter at the C2 sample-bank pitch. Wavetable dampening scales the Fourier terms at their playback frequencies.

To repeat the PCM check, stage `carts/audio-waveforms.p8` under `data/p8`, open the Game Boy in a normal client and start AVI capture before running `cl_cmd p8_load audio-waveforms`. The cart logs its segments and stops each isolated voice before moving to the next one. To capture the Education mix at 22,050 Hz, run `node tools/pico-8/education-runner.cjs <local-0.2.7-bundle> tools/pico-8/carts/audio-waveforms.p8 --audio <output.wav>`. The program logs each segment's start sample.

In the first shipping-engine PCM run, the baseline was silent for the wavetable and nested reference segments. The implementation sustained a 131 Hz fundamental with a 392 Hz third harmonic at 35.3% of the fundamental. Education measured 36.5% in the same fixture. An edit during playback changed the dominant frequency to 262 Hz. The same run exposed higher harmonics vanishing after the engine mixer stepped past a loop boundary. The updated multi-resolution basis uses shorter periods for higher harmonics (42 packaged WAVs in `zzz-gameboy-pico8.pk3`) so the source step stays at or below one sample per mixer sample.

A full real-DarkPlaces 44.1 kHz PCM capture against Education Edition 0.2.7 22.05 kHz PCM verified all 19 segments of `carts/audio-waveforms.p8` on the revised backend:
- Built-in waveforms `0`–`5` matched Education's harmonic ratios within ~1–2%.
- High harmonics sustained cleanly from 0.08 s through 0.36 s with zero loop overrun (`wave-0` 130/392/1177 Hz; `wave-7` 2616/1046 Hz).
- Dampening matched Education's RMS attenuation (`dampen-1` ratio 0.955 vs Education 0.953; `dampen-2` 0.886 vs 0.884), along with `nested-dampen`, `nested-wave`, `nested-sfx`, `nested-cycle`, and `wavetable-rom` (261 Hz fundamental + 1046 Hz harmonic at 34.1% vs Education 34.4%).
- Live RAM edits (`wave-edit` and `four-voices`) updated all active voices immediately; `four-voices` (using distinct SFX slots `8`–`11` referencing wavetable slot 0) measured 4× single-voice RMS (0.2743 vs 0.0684).
- Seventeen channel-allocation, music-channel stealing, and same-SFX deduplication probes matched Education 0.2.7 byte-for-byte, and `audio-sequencer` and `input-audio` passed with zero failures.
- Built-in and custom-wavetable `detune1`/`detune2` filters are now supported and calibrated directly against Education Edition 0.2.7 PCM:
  - Built-in triangle (`w0`): `5/6` primary + `5/12` secondary at `0.75×` (`detune1`, 196.2 Hz) and `1.5×` (`detune2`, 392.4 Hz).
  - Built-in phaser (`w7`): `1.0×` primary + `0.5×` secondary at `0.975×` (`detune1`) and octave-up `1.9815×` (`detune2`).
  - Other built-in waveforms (`w1`–`w5`): `5/6` primary + `5/12` secondary at `0.99485×` (`detune1`) and octave-up `1.9897×` (`detune2`, verified in live DarkPlaces PCM on `w3_det2` at `520.6 Hz` with exact `0.500` secondary/primary ratio).
  - Custom wavetable instruments (SFX 0–7, child or parent flags): `2/3` primary + `1/3` secondary across the top 6 Fourier terms (12 channels total within `P8_WAVETABLE_CHANNEL` `16..27`) at `0.99485×` (`detune1`, live DarkPlaces `wt_child_det1` beat ratio `2.908` vs Education `2.799`) and octave-up `1.9897×` (`detune2`, live DarkPlaces `wt_parent_det2` primary `0.0977` = `2/3` of `wt_clean` `0.1466` + secondary `0.0489` at `520.6 Hz`, ratio `0.500`). Education 0.2.7 measurements confirmed that `buzz` and `noiz` do not alter wavetable instruments (only built-in waveforms and sequenced custom instruments).
- Built-in `buzz`, metallic `noiz`, and 4-voice polyphonic `reverb1`/`reverb2` filters are now supported (27 additional looped WAVs in `assets/gameboy/sound/p8/`, bringing the packaged audio bank to 69 WAVs in `zzz-gameboy-pico8.pk3`), verified in live DarkPlaces 44.1 kHz PCM against Education Edition 0.2.7 22.05 kHz PCM:
  - `buzz` (SFX flag bit 2): asymmetric triangle (`w0b` harmonics `[1.0, 0.12, 0.14, 0.02, 0.03]` vs Education `[1.0, 0.12, 0.16, 0.04, 0.06]`), steeper tilted saw (`w1b`), attenuated saw (`w2b`), 40% pulse (`w3b` `[1.0, 0.31, 0.20, 0.25, 0.0]` vs Education `[1.0, 0.28, 0.22, 0.23, 0.02]`), 21.875% pulse (`w4b` `[1.0, 0.77, 0.47, 0.15, 0.09]` vs Education `[1.0, 0.78, 0.46, 0.14, 0.09]`), octave-buzz double-crest organ (`w5b` H2-dominant at 1.77× H1), grittier noise (`w6b`), and buzz-triangle phaser (`w7b`), each with `dampen-1` and `dampen-2` variants.
  - Metallic `noiz` (SFX flag bit 1 on instrument 6): switches from filtered brown noise to pitched stepped white noise with linear frequency scaling (`w6n` at C2 measured zero-crossing rate 286.7 Hz vs Education 269 Hz; clean `w6` was ~2,600 Hz).
  - Polyphonic `reverb1`/`reverb2` (SFX flags 24 / 48): 4-slot note echo ring buffer per PICO-8 channel on dedicated channels `P8_REVERB_CHANNEL = 10..13` with 16.6 ms (`reverb1`) and 33.2 ms (`reverb2`) delay periods and 0.5× feedback per period, supporting both built-in waveforms and wavetable instruments (feeding the dominant non-DC Fourier basis term). Live DarkPlaces 44.1 kHz PCM verified dry cutoff (`arp_rev0` 52 ms dry -> 0.0000 at 66.4 ms), `reverb1` 168 ms halving tail (`arp_rev1`), and overlapping alternating multi-note `reverb2` echoes on rapid 16.6 ms arpeggios (`arp_rev2` 283 ms and `wt_arp_rev2` 315 ms alternating `G2`/`C2` and `C3`/`E2` every 16.6 ms and halving every 33.2 ms), stopping immediately on `sfx(-1)`, mute, or reset.
- Hardware audio control registers (`0x5f40..0x5f43` and `0x5f2f`), verified against Education Edition 0.2.7:
  - `0x5f40`: per-channel bitmask where the low nibble (`0x01 << ch`) halves both sequencer clock rate and playback pitch, and the high nibble (`0x10 << ch`) halves playback pitch (`-1` octave) while keeping clock rate unchanged.
  - `0x5f41`: per-channel forced reverb (`0x01 << ch` forces `reverb2`, `0x10 << ch` forces `reverb1`).
  - `0x5f42`: per-channel hardware bitcrush/distort (`0x01 << ch` strong / `0x10 << ch` light, approximated via buzz/detune shaping on built-in waveforms and wavetables).
  - `0x5f43`: per-channel forced low-pass dampen (`0x01 << ch` forces `dampen2`, `0x10 << ch` forces `dampen1` on both built-in waveforms and wavetables).
  - `0x5f2f`: `1` pauses audio sequencing and silences active outputs without losing channel note position (`stat(46)`/`stat(50)` preserved); `2` keeps cartridge audio playing while the Game Boy pause menu is open.

## Permanent live-PCM regression fixture (`audio-filters.p8`)

`carts/audio-filters.p8` and `tools/pico-8/verify-audio-pcm.py` provide a repeatable end-to-end live-PCM regression comparing Education Edition 0.2.7 (22.05 kHz WAV) against real DarkPlaces Game Boy playback (44.1 kHz uncompressed AVI PCM; temporary `.avi` deleted immediately after extraction):

```powershell
python tools/pico-8/verify-audio-pcm.py `
  --bundle C:/path/to/pico8_edu_0207.js `
  --dp C:/path/to/darkplaces-sdl.exe `
  --basedir C:/path/to/xonotic `
  --build build/feat/gameboy-pico-weapon `
  --workdir C:/path/to/scratch/audio-pcm-verify
```

The fixture exercises 10 burst-delimited phases (`silence`, `w0_clean`, `w0_buzz`, `w6_noiz`, `w2_detune2`, `wt_detune2`, `reverb2_arp`, `hw_half_pitch` via `0x5f40=0x10`, `hw_dampen2` via `0x5f43=0x01`, and `hw_pause_5f2f` via `0x5f2f=1`) and checks 20 spectral, tail-decay, and silence assertions across both runtimes.

## Remaining differences

The shipped client QuakeC sound API plays samples by name and changes an existing channel's pitch, volume and flags. Its file and string-buffer writers are text APIs. Its client builtin table exposes no call for uploading or queueing pulse-code modulation (PCM) samples. The wavetable backend therefore limits the number of terms (12 per voice, or 6 primary + 6 secondary when detuned, 48 wavetable mixer loops total) and omits frequencies it cannot play with a reliable source step. Notes, effects, reverb taps (4 overlapping echo voices per channel; wavetable reverb feeds the dominant harmonic), and envelope updates are still scheduled per render frame rather than sample-accurately. Hardware `0x5f42` bitcrush/distort uses buzz/detune sample approximations rather than sample-by-sample PCM quantization, and exact phase continuity on live wavetable edits remains open. [DarkPlaces sound builtin](https://github.com/DarkPlacesEngine/darkplaces/blob/master/clvm_cmds.c) · [PICO-8 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html)
