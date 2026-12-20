# PICO-8 differential tests

Run `differential.mjs` with Node.js 20 or newer. The native reference is the official Lexaloffle PICO-8 executable with the `-x` command-line option. DarkPlaces needs the native SDL client, Xonotic base data with the `dance` map, the Game Boy companion PK3, and a directory containing `csprogs.dat`, `progs.dat`, and `menu.dat` for each build. Save the baseline files before rebuilding the patch.

```powershell
node tools/pico-8/differential.mjs `
  --native C:/path/to/pico8.exe `
  --darkplaces C:/path/to/darkplaces-sdl.exe `
  --basedir C:/path/to/xonotic `
  --assets C:/path/to/zzz-gameboy-pico8.pk3 `
  --baseline C:/path/to/baseline-build `
  --patched C:/path/to/patched-build `
  --out C:/path/to/new-results-directory `
  --js-reference
```

The output directory must be new. The runner creates isolated profiles below it and stages copies of the cartridges and DarkPlaces build files there. Use `--case graphics` or repeat `--case` to run a subset. For a slower Xonotic startup, increase `--startup-seconds` from its default of 15. Omit flags for unavailable runtimes. The report records missing native and DarkPlaces runs. `--js-reference` adds the repository's JavaScript interpreter as a separate comparison.

`--education PATH_TO_PICO8_EDU_JS` runs a local copy of Lexaloffle's Education Edition in a Node subprocess. The adapter supplies a canvas and memory filesystem. The vendor runtime executes the cartridge and reports its own screen memory, palette and checkpoints. The report records the bundle hash. `--celeste PATH_TO_CELESTE_P8` adds the title and first-room replay for the original Celeste. `--terra PATH_TO_TERRA_P8` adds the Terra title. Supply locally extracted text cartridges. The official players enforce their cartridge limits, and the added instrumentation can exceed the token budget of a nearly full game. A missing reference capture makes that comparison inconclusive. [Education Edition](https://www.pico-8-edu.com/)

- **Graphics** exercises shape outlines and fills, clipping, camera offsets, sprite flips and scaling, tile flags, palette remapping, transparency, stipple patterns, and text.
- **Video bank** redirects drawing to extended RAM and writes through both address windows. Reading the drawing window yields `13`, then 16,380 copies of `8`, then `64`. The display palette maps `8` to colour 136. The physical LCD still shows 16,384 pixels of colour 2 from its front buffer. Both the instrumented dump and the unmodified Education canvas exercise this distinction.
- **Starfall** runs the title and a replay with a start press, right and left movement, and release. Checkpoints record mode, tick, player X, score, lives, and the active falling object count.
- **SMB** runs the title and a replay that starts World 1-1, moves right, and jumps. Checkpoints record the world index, transition counters, Mario's position, lives, and coins.

The runner instruments copies of the shipped cartridges and calls their original callbacks. It seeds randomness with `srand(1)`. DarkPlaces uses its `p8_bench` input replay. The native cartridge supplies the same player-zero button masks through local `btn` and `btnp` shims, so this compares gameplay with scripted input. Physical input and the native button APIs are outside the test.

Each runtime writes a 128 by 128 framebuffer as raw color indices in `.hex` and a palette-resolved `.png`. The native cartridge logs its framebuffer and display palette. DarkPlaces logs the framebuffer with `cl_cmd p8_screen`. Builds that implement `cl_cmd p8_screen lcd` also export the decoded rectangles used for the in-game screen. The runner checks the reconstructed pixels against the palette-mapped framebuffer. The fixture suite uses the global display palette throughout each final frame. Projected geometry, lighting, and scanline palette changes are outside this comparison.

`report.json` records cartridge and build hashes, replay masks, benchmark results, state checkpoints, differences, and capture errors. Runtime logs are in each profile. A capture error, a reconstruction mismatch, or a patched-vs-native mismatch exits with code 1. Baseline and JavaScript comparisons are diagnostic.

## Super Mario Bros. World 1-1 replay

Run the shipped cart directly in the local Education Edition 0.2.7 bundle. The replay inserts the same startup seed as the DarkPlaces benchmark. It presses start on callback 3, holds right on 151–215, holds right and jump on 216–230, and holds right on 231–285.

```powershell
$env:P8_EDUCATION_027 = 'C:/path/to/pico8_edu_0207.js'
node tools/pico-8/education-runner.cjs $env:P8_EDUCATION_027 assets/gameboy/data/p8/smb.p8 --replay tools/pico-8/replays/smb-world-1-1.json
node --test tools/pico-8/education-replay.test.cjs
```

The test checks the World 1-1 canvases against the RGB24 hashes measured from the production DarkPlaces liquid crystal display (LCD) diagnostic. To collect new LCD output, load the same `smb` cartridge into a production DarkPlaces client. For each checkpoint, start a fresh `cl_cmd p8_bench N "MASKS"`, wait for its matching completion line, then use `cl_cmd p8_screen lcd`. Convert the plan's decimal masks to space-separated hexadecimal for `MASKS`. The last mask repeats in both runners.

Education ran callbacks 153–154 and 155–156 in pairs after stalls near the level transition and presented one canvas per pair. The old replay advanced once per presentation, so the frame 216 jump reached the game on callback 218. The runner now advances by both callbacks and associates the canvas with the second. If Education combines updates across a requested input edge or skips a requested canvas, the runner reports the replay failure. A diagnostic copy of the game recorded matching button state, Mario's position, camera position and other game state on all 285 callbacks after the fix.

| Cartridge callback | Education counter before | Education counter after | RGB pixels different before | RGB pixels different after |
|---:|---:|---:|---:|---:|
| 1 | 21 | 21 | 0 | 0 |
| 2 | 22 | 22 | 2,520 | 2,520 |
| 3 | 23 | 23 | 2,520 | 2,520 |
| 4 | 24 | 24 | 1,160 | 1,160 |
| 10 | 30 | 30 | 0 | 0 |
| 150 | 170 | 170 | 0 | 0 |
| 215 | 237 | 235 | 1,938 | 0 |
| 230 | 252 | 250 | 1,914 | 0 |
| 285 | 307 | 305 | 2,193 | 0 |

Each comparison checks 16,384 pixels. Super Mario Bros. writes extended colors to the display palette on its first callback. Education 0.2.7 intentionally shifts even rows left and switches palette banks at patterned positions on the composed host canvas for 150 ms. The original checkpoint set sampled the effect on callbacks 2–4. A denser replay captured it through callback 9, with 2,520 changed pixels on callbacks 2–3 and 1,160 on callbacks 4–9. Callback 10 is the first submission after the effect expires. [PICO-8 developer discussion](https://www.lexaloffle.com/bbs/?tid=36247)

A fresh production client build matched the Education cartridge indices and palette-mapped pixels at every pixel on callbacks 2–10, 150, 215, 230, and 285. Reproducing Education's host effect from the Game Boy liquid crystal display (LCD) output accounted for every canvas pixel on those checkpoints. The archived frame 1 LCD also matches the fresh Education canvas. The timed production rerun missed a post-benchmark LCD dump for frame 1. The Game Boy LCD diagnostic reconstructs the rectangles the renderer uses for the cartridge image. The Education host effect remains visible in the original canvas captures and the unadjusted pixel counts.

Reproduce the per-pixel analysis with the saved trace files. The output records the `(x, y)` and both RGB colors for every mismatch, plus the difference count against the host-effect model.

```powershell
$trace = 'build/p8-education-playback/smb-synchronized'
node tools/pico-8/compare-smb-startup.mjs "$trace/startup-education-trace.json" "$trace/startup-production-trace.json"
```

The reproduction used the Education bundle with SHA-256 `e657e14c1cda226bf1c9875981170eb79551f141f428c6fc12d06b9b2a69442c` and the shipped cart with SHA-256 `3f3028442d9433b9bd21427e38595ccb3c708e26ad7742999dc7e196d9976ee8`. The production client build, actual game frames and canvas comparison hashes are recorded in the local `build/p8-education-playback/smb-synchronized/report.json`.

The official command-line interface and cartridge logging are documented in the [PICO-8 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html).

## Run the local Poom regression tests

Set the following paths in PowerShell. The build directory needs the three DAT files and `zzz-gameboy-pico8.pk3`. The Xonotic base directory needs the `dance` map.

```powershell
$env:POOM_ARCHIVE = "$HOME/Downloads/lexaloffle-archive"
$env:P8_BUILD = "C:/path/to/gameboy-build"
$env:P8_DARKPLACES = "C:/path/to/darkplaces-sdl.exe"
$env:P8_BASEDIR = "C:/path/to/xonotic"
node --test tools/pico-8/poom-replay.test.mjs
```

The tests skip unless `POOM_ARCHIVE` is set. Once enabled they require the exact local files `carts/poom_0-9.p8.png`, `multicart_deps/poom_1.p8.png` and `multicart_deps/poom_e1.p8.png`. The runner verifies each file's SHA-256 digest, extracts temporary copies and removes the profiles on test exit. Keep the archive outside the repository. No downloads are required. Allow about two minutes for both runs. Set `P8_STARTUP_SECONDS` above 25 if the client needs longer to load the map.

The first replay walks, turns and fires in the unmodified Hangar level. The second forces the game-over condition after four seconds of cartridge time in the temporary level copy. It selects retry and exercises the lookup of the versioned title cart. Both compare frame counts, framebuffer checksums and all 128 rows of the displayed image against digests from the Game Boy build at `e17f5015`. The checks detect changes from that build. Frame timings are diagnostic and depend on the host.

## Replay a cart near the token limit

Pass `--canvas --education PATH_TO_PICO8_EDU_JS` to `differential.mjs` with `--patched`, `--assets`, `--basedir`, `--darkplaces` and a fresh `--out` directory to compare the original games directly. Optionally supply `--celeste` and `--terra` with local copies of those carts. This mode runs the original cartridge code in both players, drives player-zero input through the host and compares the full Education RGB image to the Game Boy LCD. The report records the RGB hash, number of different pixels and first difference per checkpoint. For example, `--case smb-play` tests World 1-1 at frame 285, and `--case terra-play` compares Terra update 280 after its three startup flips. The adapter checks the official 0.2.7 bundle hash before setting the initial RNG state to 1.

For a cartridge too large for the logging wrapper, capture the Education player's actual canvas. The following example runs eight presentations, presses the first action button on the third and holds the final input mask through the end.

```json
{"frames":8,"keys":[0,0,16,0],"checkpoints":[1,3,8]}
```

```powershell
node tools/pico-8/education-runner.cjs C:/path/to/pico8_edu.js C:/path/to/cart.p8 --replay plan.json > capture.json
```

The runner uses the original cartridge and a repeatable host clock. Add `"runtimeSeed":1` to match the DarkPlaces benchmark seed with the supported Education 0.2.7 bundle. The runner verifies the bundle hash and replaces the clock-derived arguments to the native random-number initializer in memory. The cartridge source and its own calls to `srand()` keep their original behavior. The alternative `"seed":1` inserts a call to `srand(1)` before the cartridge executes and costs cartridge tokens.

Each capture records the replay frame, the player's reported frame number, the input mask, and a 128×128 RGB24 image encoded in base64. The top-level output also includes `skippedDraws`, listing any 1-based replay frames whose `_draw()` call Education skipped during a combined-update CPU stall (handled for both 60 Hz — including single-tick 60-to-30 Hz CPU-cycle drops — and 30 Hz cartridges as long as no input edge or checkpoint falls on a skipped frame). The RGB capture measures visible colors. Two screen indices that map to the same color compare equal. Use the replay frame to align input and regular updates. The Education counter also includes ticks spent in startup. DarkPlaces counts explicit `flip()` calls as benchmark presentations.

The refreshed official 15-checkpoint `--canvas` report (`build/p8-compatibility/physical-lcd-canvas/report.json`) verifies `csprogs.dat` SHA-256 `22d308791f076d9ca15844f1edf72817dd3500e2a39684b177b8ce4f2cd628fa` at 0 / 16,384 differing displayed pixels across all 15 checkpoints.

## Multi-cart and `#include` differential runs (`--extra-cart`)

Both `education-runner.cjs` and `differential.mjs` accept repeatable `--extra-cart [MOUNT_REL=]FILE` flags to mount companion cartridges or `#include` files under `/user_data/carts/` (Education) and `data/p8/` (DarkPlaces). Combine with `--cart`, `--frames`, `--keys`, `--init-flips`, and `--target-cart` (`--case custom`) to compare arbitrary multi-file or multi-cart games pixel-for-pixel in one command:

```powershell
# Multi-file #include fixture
node tools/pico-8/differential.mjs --canvas --education $env:P8_EDUCATION_027 `
  --darkplaces C:/path/to/darkplaces-sdl.exe --basedir C:/path/to/xonotic `
  --assets build/feat/gameboy-pico-weapon/zzz-gameboy-pico8.pk3 `
  --patched build/feat/gameboy-pico-weapon `
  --cart tools/pico-8/carts/include-main.p8 --frames 2 --case custom `
  --extra-cart tools/pico-8/carts/include-lib.lua `
  --extra-cart tools/pico-8/carts/include-tabs.p8 `
  --extra-cart include-sub/nested.lua=tools/pico-8/carts/include-sub/nested.lua `
  --out C:/path/to/out-include

# Multi-cart load() transfer (e.g. 2-cart Air Pico: 1 loader flip -> mot_airpicogame.p8)
node tools/pico-8/differential.mjs --canvas --education $env:P8_EDUCATION_027 `
  --darkplaces C:/path/to/darkplaces-sdl.exe --basedir C:/path/to/xonotic `
  --assets build/feat/gameboy-pico-weapon/zzz-gameboy-pico8.pk3 `
  --patched build/feat/gameboy-pico-weapon `
  --cart C:/path/to/mot_airpico_local.p8 --extra-cart mot_airpicogame.p8=C:/path/to/mot_airpicogame.p8 `
  --target-cart mot_airpicogame.p8 --init-flips 1 --frames 30 --case custom `
  --out C:/path/to/out-airpico
```

For Terra v1.4.4b, pass a local copy of the original cart and `tools/pico-8/replays/terra-1.4.4b.json`. The first three DarkPlaces benchmark frames are Terra's world generation messages. Prepend three zero button masks when benchmarking. Education replay frame 1 then corresponds to DarkPlaces presentation 4. The action button is pressed on updates 65 and 145. The final checkpoint is update 280, DarkPlaces presentation 283.
