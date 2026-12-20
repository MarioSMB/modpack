# Adding PICO-8 Cartridges to the Game Boy

The Game Boy weapon loads plain-text **`.p8`** cartridges directly.

Many games downloaded from the PICO-8 BBS come as **`.p8.png`** image cartridges. Because stock DarkPlaces cannot read raw binary PNG bytes from QuakeC, `.p8.png` files need to be converted into `.p8` text files before the Game Boy can play them. No engine modifications are required — you can do this automatically when building the mod, or with one command for an already-installed game.

---

## Easiest: the PICO-8 Cart Converter app

A small window you drag cartridges onto. It converts them, checks each one with the Game Boy's compiler, lets you test-run the first seconds, and saves the `.p8` files where the Game Boy finds them.

1. Install [Node.js](https://nodejs.org/) (v20 or newer). Nothing else is needed.
2. Start the converter:
   - **Windows:** double-click `tools/pico-8/p8-converter.cmd`.
   - **Linux / macOS:** run `tools/pico-8/p8-converter.sh` (or `node tools/pico-8/converter-gui/server.mjs`).
3. Drop `.p8.png` files, or whole folders of them, onto the window. Each cart gets a card showing its label, title, author, size and status:
   - **Ready**: converted, and the Game Boy's compiler accepts it.
   - **Check notes**: converted, with something to know first (a multi-cart game that needs its companion carts, or an `#include` that needs its files beside it).
   - **Will not run**: converted, but the compiler rejected the code, so the cart will not start in-game.
   - **Failed**: not a PICO-8 cartridge image.
4. Optional: **▶ Test run** plays the first 3–20 seconds in the reference PICO-8 interpreter (`tools/pico-8/pico-8.mjs`). **{ } Code** shows the extracted Lua. **⬇ Download .p8** saves a single file anywhere. The test run cannot pause inside a `flip()` loop (a title screen or whole game drawn outside `_update`/`_draw`), so those carts stop in the preview with a note saying so; the in-game Game Boy runs them.
5. Under **Save to**, choose a destination:
   - **Xonotic user folder**: `data/p8` in your Xonotic user directory. Playable right away, no rebuild.
   - **Mod source**: `assets/gameboy/data/p8` in this repo, packed into `zzz-gameboy-pico8.pk3` by the next `./build.sh -a`.
   - Any other folder, typed in or picked with **Browse…**.
6. Optionally type a **Category** (a sub-folder, which becomes a menu category such as `platformers` or `action/shmups`), or tick **Use dropped folder names as categories**. Then press **Save**. Each saved card shows the console command that loads it, for example `cl_cmd p8_load platformers/celeste`.

The output is byte-for-byte identical to the `extract` command below and to the `build.sh -a` auto-extraction, because all three use the same extractor (`tools/pico-8/p8png.mjs`).

The converter runs a private web server on `127.0.0.1` only. It opens as an app window in Edge or Chrome, and closing that window stops it. Pass `--browser` to use a normal browser tab instead (it then stops after 30 idle minutes, or when you click **Quit**). Other options: `--no-open` and `--port N`.

---

## Option 1: Building the mod (automatic)

If you are building the modpack with `build.sh`, you can drop `.p8.png` files straight into the Game Boy folder and let the build script convert them for you:

1. Copy your `.p8.png` file(s) into `assets/gameboy/data/p8/`.
2. Make sure [Node.js](https://nodejs.org/) (v20 or newer) is installed and on `PATH`.
3. Build and package the modpack:

   ```bash
   ./build.sh -a
   ```

What happens during the build:

- `build.sh` copies `assets/gameboy/` into a temporary staging folder and automatically converts every `.p8.png` in `data/p8/` into a matching `.p8` file inside `zzz-gameboy-pico8.pk3`.
- If a `.p8` file with the same name already exists in `assets/gameboy/data/p8/`, `build.sh` keeps your `.p8` file and skips re-extracting the `.p8.png`.
- Your source folder stays clean (no extra generated `.p8` files are written into `assets/gameboy/data/p8/`), and raw `.p8.png` files are omitted from the `.pk3` to save space.

---

## Option 2: Adding a game without rebuilding (one command)

If you already have the game installed and just want to drop in a new cartridge:

1. Convert the `.p8.png` file to `.p8` using the included extractor:

   ```bash
   node tools/pico-8/pico-8.mjs extract path/to/mygame.p8.png
   ```

   This writes `path/to/mygame.p8` right next to the original file. You can also pass an explicit output path as a second argument:

   ```bash
   node tools/pico-8/pico-8.mjs extract path/to/mygame.p8.png data/p8/mygame.p8
   ```

2. Copy the resulting `.p8` file into your Xonotic/DarkPlaces `data/p8/` folder (for example, inside your game's user directory `data/p8/`).
3. In-game, raise the Game Boy and open the cartridge menu (`Alt-Fire`, or `Ctrl+Tab` in mouse/keyboard games) — your new cartridge appears automatically. You can also load it from the console:

   ```text
   cl_cmd p8_load mygame
   ```

---

## Organizing games into folders (categories)

The Game Boy menu supports an **unlimited number of cartridges** and automatically turns subfolders inside `data/p8/` into **categories**. This works for both loose folders in your game directory and folders packaged inside `zzz-gameboy-pico8.pk3` (up to 5 folder levels deep).

Example folder layout:

```text
data/p8/
  starfall.p8                 -> appears in GENERAL (and ALL GAMES)
  action/
    celeste.p8                -> appears in ACTION
    shmups/
      r-type.p8               -> appears in ACTION/SHMUPS
  platformers/
    smb.p8                    -> appears in PLATFORMERS
  puzzle/
    tetris.p8                 -> appears in PUZZLE
```

How the menu behaves:

- **With folders:** The main Game Boy menu shows a **CATEGORIES** list (`FAVORITES` and `RECENT` at the top when non-empty, `ALL GAMES`, `GENERAL` for any games placed directly in `data/p8/`, plus one entry for every folder with its game count). Select any category (`Fire` / `Space` / `Enter`) to open the full-screen 9-row category browser.
- **Without folders (16+ games):** If you drop 16 or more games directly into `data/p8/` without creating subfolders, the menu automatically groups them into **A–Z letter categories** (`0-9 / #`, `A - F`, `G - M`, `N - S`, `T - Z`, plus `ALL GAMES`, `FAVORITES`, and `RECENT`) so large flat libraries stay easy to browse.
- **Without folders (< 16 games):** Small libraries stay a direct scrollable `CARTRIDGES` list, with `FAVORITES` and `RECENT` appearing right at the top once populated.
- **Favorites and Recently Played (persisted across sessions):**
  - Press **`F`** while highlighting any game in the menu to star/unstar it (marked with a golden pixel star), or run `cl_cmd p8_fav [cart]` in the console.
  - The **`RECENT`** category automatically tracks your last 10 played cartridges (most recent first). Both lists persist across restarts in your user data directory (`p8_library.dat`).
- **Fast navigation for large libraries:**
  - `W` / `S` (or Up / Down): move selection (hold to scroll rapidly).
  - `A` / `D` (or Left / Right): jump a full page at a time through long game lists, or cycle directly between categories when highlighting `< BACK [A/D: CAT]`.
  - `F`: toggle favorite on the highlighted game.
  - `Backspace` (or selecting `< BACK`): return to the category list.
- **`.p8.png` auto-extraction works in subfolders too:** Dropping `.p8.png` files into `assets/gameboy/data/p8/<category>/` and running `./build.sh -a` automatically extracts them into matching category folders inside `zzz-gameboy-pico8.pk3`.

---

## Multi-cart games and `#include` files

- **Multi-cart games** (carts that call `load("other_cart.p8")`, `load("#other_cart")`, or `reload(..., "other_cart.p8")`): convert every `.p8.png` in the set to `.p8` and place all of them together (either in `data/p8/` or inside the same category subfolder such as `data/p8/3d/`). The loader checks the active cartridge's folder first so companion carts resolve automatically.
- **Multi-file development carts** using `#include`: place the `.lua`, `.txt`, or `.p8` files (including any subdirectories referenced by `#include sub/file.lua`) in the same folder as the main `.p8` cart (or in `data/p8/`).

---

## Checking what the Game Boy sees

Open the Quake console and run:

```text
cl_cmd p8_list
```

This prints every category and playable cartridge in `data/p8/` (marking favorites with `[fav]`). You can also filter to a single category (for example, `cl_cmd p8_list platformers`, `cl_cmd p8_list favorites`, `cl_cmd p8_list recent`, `cl_cmd p8_list a-f`, or `cl_cmd p8_list general`), toggle favorites (`cl_cmd p8_fav [cart]`), or load any game directly by relative path (`cl_cmd p8_load platformers/smb`) or unique short name (`cl_cmd p8_load smb`). If you accidentally dropped an unconverted `.p8.png` into `data/p8/` (or any subfolder), the Game Boy logs a reminder in the console that points to the converter app and the exact `extract` command:

```text
p8: skipped unextracted 'mygame.p8.png' (stock DarkPlaces cannot read binary PNGs; convert it with the PICO-8 Cart Converter app, tools/pico-8/p8-converter.cmd or p8-converter.sh, or run 'node tools/pico-8/pico-8.mjs extract mygame.p8.png', or rebuild with build.sh -a)
```
