# Game Boy cartridge compatibility

The target is the cartridge runtime in Lexaloffle PICO-8 0.2.7. The Game Boy executes PICO-8 Lua in the Quake client, keeps a 128×128 indexed framebuffer and converts that framebuffer into coloured rectangles on the 3D model. A cart can produce the right bytes in screen RAM and still look wrong on the model. No single pass percentage describes all three stages. [Official manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html) · [0.2.7 changes](https://www.lexaloffle.com/bbs/?pid=172254)

A fresh package passed all 48 general conformance checks and reproduced the official displayed colours at the tested gameplay checkpoint for each of seven games. The checkpoints were Starfall 54, Frog 60, Celeste 120, Elephant 140, GOAT 210, Super Mario Bros. 285 and Terra 283 (update 280 after three startup frames). Each image contains 16,384 pixels. The sections below describe the fixes, how to replay the comparisons and the remaining differences.

## Reading the test results

| Check | What it establishes | What it leaves open |
|---|---|---|
| `cl_cmd p8_bench N <button masks>` | Runs the production parser and VM through a repeatable sequence of updates. Reports a raw screen checksum and any cart error. | Different pictures can share a checksum. The benchmark does not project the screen onto the model. |
| `cl_cmd p8_screen` | Dumps the 16,384 raw colour indices in row order. | Display palettes can change every visible colour without changing a byte here. |
| `cl_cmd p8_screen front` | Dumps the physical screen indices before display transforms and palette mapping. | A cart can point the drawing window at different RAM through register `0x5f55`. |
| `cl_cmd p8_screen lcd` | Reconstructs the model's display from its backing colour and the exact rectangles submitted to the renderer. The 32 symbols `0–9a–v` encode ordinary and extended display colours. | Camera perspective, depth testing, the engine's polygon processing and post-processing happen later. |
| A matching frame from Lexaloffle's player | Checks a real picture against an independently implemented runtime. | One frame says little about the next scene. Animation phase, random seed, saved state and input history matter. |
| A match against `pico-8.mjs` | Detects changes relative to the repository's second implementation. | The JavaScript interpreter shares implementation choices with QuakeC and can reproduce the same mistake. |

## Display regression

`carts/lcd_dense.p8` writes four colours in alternating rows and remaps one through the display palette. The expected raw rows are `12` and `34` repeated 64 times. The LCD rows are `12` and `3o` repeated 64 times, where `o` represents display colour 136. With the sampled backdrop colour this picture requires 12,288 foreground rectangles. The previous 8,192-rectangle ceiling discarded the last 4,096. The cache now accommodates one rectangle per screen pixel.

Stage the test cart in the same `data/p8` catalog as the other games. Run `cl_cmd p8_load lcd_dense`, then `cl_cmd p8_bench 1`. After the benchmark completes, dump both screens. This also exercises the hidden palette through the 3D draw path.

## Runtime areas to distinguish

| Area | Compatibility question |
|---|---|
| Drawing primitives and text | Check line endpoints, shape rasterization, the two colours of a fill pattern, transparent fills, sprite scaling and flipping, font spacing, print control codes and drawing through the current clip and camera. A sprite seen on the title screen does not exercise the other paths. |
| Graphics memory | Sprites, maps, screen data and the upper memory banks can alias. Check both directions through the draw API, `peek`/`poke`, `memcpy` and `reload`. Check changes to display palettes and hardware registers after the frame is drawn. [Bank switching in 0.2.6](https://www.lexaloffle.com/bbs/?pid=142232) |
| Lua execution | PICO-8 uses signed 16.16 arithmetic. A Quake float cannot represent every raw PICO-8 number. Compare integer and fractional halves across arithmetic, table storage, function calls and source literal parsing. A low-bit error can select a different tile or branch. |
| Frame and button timing | Test both update rates, per-frame button edges and held repeats, including custom repeat registers. Compare the same input sequence at the same emulated frame. |
| Sound and music | Verify channel state, loop release, pattern transitions, custom instruments, note effects and filters separately. The current sound backend modulates looping samples using DarkPlaces sound calls. Sequencer state and audible sample fidelity require different tests. |
| Cartridge lifecycle | Test startup, reset, manual frame loops, cart switching, includes, loading data from other carts and save data across reloads. An uninterrupted benchmark of a single cartridge covers only one lifecycle. |

The reference procedure and replay cases are in [DIFFERENTIAL.md](DIFFERENTIAL.md). Keep the reference runtime, cart revision, inputs, checkpoint and comparison surface with each result.

## Findings from the baseline

The baseline is commit `acc34b39`. Across 102 distinct function headings in the official manual, eight names had no binding (`save`, `folder`, `ls`, `run`, `resume`, `reboot`, `reset`, `info`). Six more names dispatched to a no-op (`load`, `flip`, `extcmd`, `cstore`, `menuitem`, `serial`). The count includes console commands and excludes aliases without their own headings. All 26 named drawing functions and the four map functions had bindings. Existing bindings gave a misleading picture of compatibility. For example, a clipped diagonal could lose its visible end, a screen-bank write could land in the default framebuffer, and a correctly drawn picture could lose rectangles on the Game Boy model.

## Comparison with published games

These comparisons use the actual authors' carts. The browser reference is Lexaloffle's published player. Quake's compared image is the reconstructed LCD. A static landmark can be compared exactly even when the two capture clocks differ. A full-image difference on a moving or randomly generated scene needs a synchronized replay to identify its cause.

| Game and revision | Display comparison before synchronized replay |
|---|---|
| Super Mario Bros. `smbp8-13` | One title capture agreed at all 16,384 pixels. Two later captures differed at eight pixels. [Author's release](https://www.lexaloffle.com/bbs/?tid=145191) |
| GOAT v1.1 | The 52×13 title logo agreed at all 676 pixels. The two full-screen captures differed at 276 and 337 pixels. [Author's release](https://www.lexaloffle.com/bbs/?pid=goat) |
| Celeste, BBS cart 15133 | The title capture differed at 70 pixels. Both runtimes reached the first room after the start press. The first-room capture differed at 2,590 pixels, including the clouds. [Author's release](https://www.lexaloffle.com/bbs/?tid=2145) |
| Terra v1.4.4b, `terra_1cart-44` | The complete cart generated a world and reached 120 benchmark frames. The comparison of two title screens differed at 7,469 pixels, including the procedurally drawn terrain. The title and menu were legible in both. [Author's release](https://www.lexaloffle.com/bbs/?pid=terra_1cart) |

The Celeste and Terra cartridge PNG SHA-256 values were `b8c78f53bc18cd9c8830c794093a3b724d6208de9eae290f0b84403225740188` and `61709148b44da780d728f4ca9270751964987ba84af6954c01f17b2e39379ebd` respectively. The initial Terra benchmarks spent 50.50 ms per frame over 60 frames and 34.93 ms per frame over 120, including startup. These runs establish that the cart executes. Sustained frame rate during extended play requires a separate measurement.

## Checks against the display and interpreter

- A 1280×720 DarkPlaces screenshot of the raised Game Boy matched all 16,384 expected LCD pixel centres on the dense four-colour fixture, including extended colour 136.
- Small drawing fixtures cover clipped shapes, inverted and patterned fills, sprite sampling, bank aliases, layer masks and textured lines. A separate 260-case long-diagonal comparison in DarkPlaces matched every recorded Education Edition 0.2.6 pixel mask within a 16×16 clip. The fixed-point rasterizer truncates the slope toward zero and anchors it at the upper endpoint.
- Expression-level suspension and heavy-frame time-slicing (`carts/expr-suspend.p8`) passed 41/41 checks in both Education Edition 0.2.7 and DarkPlaces, covering `flip()`, timed `print()`, and coroutine `yield()` inside complex expressions, table constructors, callees, methods, statement heads, `foreach()`, generic `for` iterators, metamethods, nested coroutines, mid-suspension garbage collection, and >50k-step top-level/`_update()`/`_draw()` host time-slicing.
- PICO-8 0.2.7 / Lua 5.2 specification checks (`carts/spec-027.p8`) passed 20/20 checks in both Education Edition 0.2.7 and DarkPlaces, covering 16.16 `pow` negative-zero and wrap behavior, shift/rotate/`idiv` metamethods and unary `~` type errors, `tonum` flag modes (`0x1`–`0x4`), `sub` argument rules, single-character `split` separators, table-hole lengths (`#t`, `all`, `count`), `add` bounds checks, `__metatable` protection, `__tostring` in `print`/`printh`/`stop`, right-to-left multi-assignment, `__pairs`/`__ipairs`, `<=` fallback via `__lt`, `palt()` bitfield returns, `pairs(nil)`, `select` bounds, `stat(5/9/101/102)`, and Lua 5.2 newline function calls.
- All 14 tested `0x5f2c` video transform modes (`0`–`3`, `5`–`7`, `128`–`131`, `133`–`135`), all 3 `0x5f5f` alternate-palette raster modes (`0x10`, `0x20`, `0x32`, with zero unexplained pixels after Education's host shimmer), and a 16,384-pixel edge-case drawing fixture (swapped bounds, zero/negative radii, fractional `spr`, negative-size `sspr`, `0x5f5e` bitplane with `fillp`/`spr`, negative-step `tline` with `0x5f38..0x5f3b` wrap) matched Education Edition 0.2.7 with zero differing pixels.
- The production interpreter and Education Edition 0.2.7 passed 36 text checks. A 240-character P8SCII grid matched across all 90 captured framebuffer rows. Timed printing matched across 13 consecutive presentations, including button state and clock behaviour. Inline audio tests also verified the sound-effect bytes and channel choices. The supported suspension sites are described in [Manual cartridge frames](MANUAL-FLIP.md).
- Persistent cartridge data now shares bytes with `0x5e00..0x5eff`. A fresh DarkPlaces profile and a reload verified the save-exists flag and the low fractional bits of a stored value. Separate input and sound checks exercise button repeats, loop release and channel status.
- Education Edition and DarkPlaces emitted identical 16.16 sine and cosine values for every one of the 65,536 fractional input angles. The VM uses a quarter-wave table and the native angular rounding. A separate fixture covers fractional arguments at the largest positive and negative integer magnitudes.
- Education Edition exposed two incorrect expectations in the original 48-check cartridge. Splitting an empty string with the default separator returns one empty field. A failed coroutine returns its error to the caller, and resuming the dead coroutine returns a separate error. The updated suite checks these behaviours.

## Synchronized game replays

| Cart and checkpoint | Difference against Education Edition 0.2.7 |
|---|---|
| Graphics fixture and banked-video fixture, frame 1 | Zero differing raw indices, displayed colours or recorded state in either case |
| Starfall, title frame 2 and movement frame 54 | Zero on all three comparisons at both checkpoints |
| Frog, movement frame 60 | Zero on all three comparisons. Before the clock correction, the frog sprite differed at 21 pixels. |
| Celeste, title frame 30 and first room frame 120 | Zero on all three comparisons at both checkpoints |

DarkPlaces also reconstructed its own framebuffer from the Game Boy screen rectangles without a single differing pixel in these seven cases. Each comparison checks the complete 128×128 image at the named checkpoint. The cartridges could still diverge between checkpoints or in later levels.

With the same cartridge source, startup seed and per-update button masks, the Education Edition and the Quake client produced identical raw pixels, display colours and recorded game state for Starfall's title and 54-frame movement replay, and Celeste's title and 120-frame first-room replay. These tests exposed two independent causes of divergent pictures. Celeste generates its clouds before `_init()`, so the harness must seed the machines before the cartridge's main chunk executes. Starfall passes `.8` to `rnd()`. Rounding that literal up one unit changes the random remainder and the speed of each star. The corrected parser truncates the fractional literal as the native player does.

Frog exposed a third cause. Its sprite animation follows `t()`. The official runtime enters the main chunk at one thirtieth of a second. The first update advances the clock again at the cartridge's selected rate. Measuring timestamps inside the main chunk, initialization, update and draw identified the one-frame offset that changed the frog's pose.

For two larger cartridges we also compared the Education player's RGB canvas with the LCD rectangles produced by a fresh DarkPlaces package. GOAT matched at its title on frame 60 and again on frame 210 after the start and movement inputs. Elephant matched at frames 30 and 140 after a start press, dialogue presses and movement. All four comparisons had zero differing pixels out of 16,384. These runs compared the visible output without instrumenting the games to export their internal state.

For Super Mario Bros. the Education player executed two updates per presentation twice during World 1-1 startup. Counting each presentation as one update delivered the jump two callbacks late. After correcting the replay, all 285 traced callbacks agreed, and frames 215, 230 and 285 matched at every displayed pixel. Education briefly shifts rows and changes their palette after the cart first enables an extended display colour. The host effect explains every extra pixel in presentations 2–9. The cartridge framebuffer and its mapped colours matched DarkPlaces throughout the transition.

Terra v1.4.4b uses all 8,192 cartridge tokens and generates its terrain at startup. The comparison set the RNG seed at the Education host's initialization point so the original cart could run unchanged. Even after matching seeds, 666 title pixels and 5,059 world-entry pixels differed. The Game Boy now honours draw-mode bit 4 when measuring printed text and the argument count when `pal()` receives an explicit nil. With both fixes the three world-generation presentations and all 13 gameplay checkpoints through update 280 matched the Education canvas exactly. [Replay procedure](DIFFERENTIAL.md)

### Additional published-cartridge verification (5 extra BBS releases)

Five additional published PICO-8 cartridges were tested pixel-for-pixel in DarkPlaces (`p8_screen lcd`) against Education Edition 0.2.7 (`pico8_edu_0207.js`, `runtimeSeed: 1`):

| Game (BBS `.p8.png` SHA-256 prefix) | Title checkpoint | Active gameplay checkpoint | Notes |
|---|---|---|---|
| PICORACER-2048 (`a88221fb`) | Frame 40: 0 / 16,384 diff | Frame 180: 0 / 16,384 diff | 3D pseudo-Mode-7/raycast racer; full title + race progression matched exactly. |
| Just One Boss (`9604f352`) | Frame 30: 0 / 16,384 diff | Frame 150: 0 / 16,384 diff | Bullet-hell action cart; full title + boss arena gameplay matched exactly. |
| Porklike (`b9296d1a`) | Frame 30: 0 / 16,384 diff | Frame 150: 0 / 16,384 diff | 60 Hz roguelike using explicit `flip()`; full title + dungeon gameplay matched exactly. |
| Celeste Classic 2 (`15b1f263`) | Frame 30: 0 / 16,384 diff; Level 1 entry (frame 112, post-`px9_decomp()`): 0 / 16,384 diff | Frame 150: 0 / 16,384 diff once Education's 2 CPU-throttle skipped `_draw()` calls (`f=113,114`) are accounted for | Testing exposed that `px9_decomp()` in `_update()` exceeded `P8_STEP_LIMIT = 50000`; generalizing host time-slicing across `_update()`/`_draw()` fixed it cleanly. |
| Dusk Child (`4ab7f32c`) | Frame 30: 0 / 16,384 diff (after Education's 3 blank `_init()` presents) | Frame 150: 0 / 16,384 diff once Education's 18 CPU-throttle skipped `_draw()` calls during the 128×128 fadeout (`f=32..66`) are accounted for | Testing exposed that the 128×128 `pget`/`fadepix`/`pset` fade loop in `_draw()` exceeded `P8_STEP_LIMIT = 50000`; generalized host time-slicing fixed it cleanly. |

## Runtime functions and sound

The `api-surface.p8` cart queried 127 names in both Education Edition and the production Quake VM. The reported Lua types agreed for 116. Education additionally exposes the console functions `cd`, `dir`, `folder`, `help`, `info`, `ls`, `mkdir`, `reboot`, `save` and `splore`. Quake also exposes `error`, which returned nil in Education. A matching function type establishes its presence only. For example, the binding for `serial` does not establish communication with GPIO hardware.

The Game Boy supports the legacy `_map_display()` cartridge interface. With bit zero of `0x5f36` set, a cartridge can draw into three additional screen buffers and select them with `stat(3)` reporting the active index. The single physical LCD presents display zero. Education Edition and DarkPlaces agreed on register behaviour, offscreen pixel readback and every displayed pixel in the red-screen/green-buffer test. [History of the multi-display interface](https://www.lexaloffle.com/bbs/?tid=49254)

The Education canvas exposed a separate bug in register `0x5f55`. A cart can paint the physical screen, redirect the drawing window to extended memory, and use the redirected window without changing the picture on the device. The first implementation showed extended memory on the Game Boy even though its drawing-window dump was byte-exact. The LCD renderer now reads the physical display buffer. The regression checks the drawing window, physical screen memory and actual Education canvas independently.

The 360-frame sound fixture (`audio-sequencer`) and `input-audio` passed with zero failures in both runtimes, and 17 channel-allocation, music-channel stealing, and same-SFX deduplication probes matched Education Edition 0.2.7 byte-for-byte. Recorded audio for custom instruments 8 and 15 agreed on the measured pitch sequences, rests and retriggers. The Game Boy supports RAM and ROM wavetables on the revised multi-resolution Fourier basis plus built-in and custom-wavetable `detune1`/`detune2` (including octave-up `detune2` at `1.9897×`), `buzz` (all 8 waveforms + dampen variants), metallic `noiz` (pitched stepped white noise on instrument 6), and 4-voice polyphonic feedback `reverb1`/`reverb2` for both built-in waveforms and wavetables (69 packaged WAVs in `zzz-gameboy-pico8.pk3`), verified in real DarkPlaces 44.1 kHz PCM against Education 0.2.7 22.05 kHz PCM. [Audio fixtures and measurements](AUDIO.md)

`cstore()` and `reload()` support the active cart, named local carts and virtual data carts. The packaged Game Boy wrote a byte into another cart's ROM, transferred control to that cart and read back the expected bytes. A normal play session saves its cartridge data snapshot in the user profile. Benchmarks keep an isolated copy through cart transfers. The in-game catalog opens text `.p8` and legacy `.txt` programs. Use the repository's `pico-8.mjs extract` command to convert a `.p8.png` to `.p8` before staging it.

The native loader and the offline compiler both support 200 locals in one function. Education Edition accepted 255 captured variables in one closure and rejected 256. DarkPlaces returned the same sum through nested closures with 255 captures using both text source and precompiled code. The `wide-closure.p8` fixture also checks that changing a captured variable survives garbage collection. All 48 general checks passed through the precompiled cartridge entry point.

Rounded rectangles use width, height and radius. The DarkPlaces implementation matched the official framebuffer for all four retained test frames and three additional edge cases, including large radii. Eight math functions (`abs`, `flr`, `ceil`, `min`, `max`, `mid`, `sqrt`, `atan2`) matched 15,794 official numerical output rows across the Quake and JavaScript runtimes.

The raised Game Boy also supports opt-in mouse and keyboard cartridges. Nineteen DarkPlaces input assertions covered text, buttons, releases, pointer projection and restoring the view after relative input. [Input mapping and controls](DEVKIT-INPUT.md)
