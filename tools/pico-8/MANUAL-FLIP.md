# Manual cartridge frames

A PICO-8 cartridge can draw and call `flip()` to display the frame and wait. The Game Boy pauses the Lua stack and submits the current framebuffer to the LCD renderer. The next emulated frame samples the buttons and resumes the saved stack. In Education Edition 0.2.7 the main chunk and `_init()` start at `0x0000.0888` seconds and their explicit flips advance at 30 Hz. The first update advances the clock again, at 60 Hz for `_update60()` or 30 Hz for `_update()`. Its draw callback sees the same time as the update. The rendered frame gets at least one engine frame before Lua can overwrite it. The Game Boy's pause and lowered-preview throttling still apply. [PICO-8 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html)

The main chunk, `_init()`, `_update()`, `_update60()` and `_draw()` can call `flip()` directly or through nested Lua functions, methods, expressions, statement heads, table constructors, argument lists, `foreach()`, generic `for` iterators, coroutines (`coresume()`), and metamethods (`__index`, `__newindex`, arithmetic, comparison, unary, `__len`, `__concat`, `__call`). Aliases of `flip()` work at all of those sites. Lua locals, upvalues, partial table constructors, pending assignment values, coroutine stacks, and active continuations are rooted during garbage collection across frames. If `_update()` or `_update60()` flips, the update resumes before `_draw()` begins. An explicit flip in `_draw()` shows the drawing so far. The ordinary presentation still occurs when the draw finishes. Heavy `_init()` work also shares the saved stack when it reaches the engine's work budget. Those time slices leave the cartridge clock and button state at the same emulated frame.

Calls that would suspend a menu-item callback report `flip() cannot suspend this call`. Manual loops must reach a suspension point within the virtual machine's per-frame step limit.

## Regression cartridges

Stage `carts/manual-flip.p8` as `data/p8/manual-flip.p8`, then run `cl_cmd p8_load manual-flip`. Run `cl_cmd p8_bench 1 "1 1 0 1"` to inspect the first frame, which is solid colour 1. Then run `cl_cmd p8_bench 39 "1 1 0 1"` to restart the cartridge and replay all 39 frames. The fixture checks `btn()`, `btnp()` edges and repeats, `t()`, control flow, method returns, and locals and assignment values under repeated allocation. The last frame is solid colour 11 and the console prints `manual-flip passed 38 resumes`.

Stage `carts/callback-flip.p8` as `data/p8/callback-flip.p8`. Run `cl_cmd p8_load callback-flip` and `cl_cmd p8_bench 7`. The fixture checks the ordering and clock of nested flips across `_init()`, `_update60()`, `_draw()` and `_update()`. A long loop between the two init flips verifies that the work budget can suspend initialization without advancing the emulated frame. The final frame is solid colour 11 and the console prints `callback flips passed`.

Stage `carts/expr-suspend.p8` as `data/p8/expr-suspend.p8`. Run `cl_cmd p8_load expr-suspend` and `cl_cmd p8_bench 120`. The fixture runs 38 checks covering `flip()`, timed `print()`, and coroutine `yield()` inside arithmetic, unary, short-circuit logic, concatenation, table constructors, callees, methods, statement heads (`if`/`while`/`repeat`/numeric `for`/`return`/multi-assign/compound assign), `foreach()`, generic `for` iterators, metamethods (`__index`, `__newindex`, `__add`, `__lt`, `<=` fallback via `__lt`, `__eq`, `__unm`, `__len`, `__concat`, `__call`, `__pairs`, `__ipairs`), nested coroutines, and garbage collection stress. Both Education Edition 0.2.7 and DarkPlaces print `expr-suspend passed=38 failed=0`.

## Timed print and inline sound

`\^1` through `\^9` present the screen and wait for 1 through 256 frames in powers of two. `\^dN` waits N frames after each glyph, including spaces, repeated glyphs, decorations and one-off bitmaps. `\^d0` clears the delay for the rest of that print. A timed print that presents a frame returns no values. The main chunk and `_init()` advance the 30 Hz cartridge clock and sample input during each wait. In `_update()`, `_update60()` and `_draw()`, the wait presents at the active frame rate and preserves the callback's `t()` and `btnp()` values. `btn()` keeps its update sample inside the update callback and tracks live input when drawing resumes. [Lexaloffle manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html#P8SCII_Control_Codes)

Timed prints use the same expression, statement, iterator, coroutine, and metamethod call sites as `flip()`, including aliases and nested Lua functions. An actual wait inside a menu-item callback reports `print() cannot suspend this call`. Ordinary printing and inline sound can run in menu callbacks as well.

`\a` plays a default beep. `\a12` plays sound effect 12, and `\a12s4l13i2v3x5c1e-g.` writes the score into slot 12 before playing it. Scores can set speed and loop points, use octaves and accidentals, add rests, and change the instrument, volume and effect. Omit the slot to use the highest inactive slot from 60 through 63. When all four slots are playing, the score reuses slot 63. Inline playback starts on the lowest free channel available to sound effects, or replaces the highest eligible sound-effect channel when those channels are full. A space ends the score and is consumed. A newline ends the score and still advances the text cursor.

Stage `carts/print-controls.p8` as `data/p8/print-controls.p8`. Run `cl_cmd p8_load print-controls`, then `cl_cmd p8_bench 13 "0 0 0 0 10 0 4"`. DarkPlaces uses hexadecimal input masks. The console prints `print controls passed`. Repeat with frame counts 1 through 13 and run `cl_cmd p8_screen lcd` after each run to compare the character reveals. Use the following plan with the Education runner's `--presents` option, which counts canvas submissions during callbacks and accepts decimal input masks.

```json
{"frames":13,"keys":[0,0,0,0,16,0,4],"checkpoints":[1,2,3,4,5,6,7,8,9,10,11,12,13]}
```

```powershell
node tools/pico-8/education-runner.cjs C:/path/to/pico8_edu_0207.js tools/pico-8/carts/print-controls.p8 --presents print-controls-plan.json
```
