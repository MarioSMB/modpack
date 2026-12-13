# Adding PICO-8 Cartridges to the Game Boy

The Game Boy weapon loads plain-text **`.p8`** cartridges directly.

Many games downloaded from the PICO-8 BBS come as **`.p8.png`** image cartridges. Because stock DarkPlaces cannot read raw binary PNG bytes from QuakeC, `.p8.png` files need to be converted into `.p8` text files before the Game Boy can play them. No engine modifications are required — you can do this automatically when building the mod, or with one command for an already-installed game.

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

## Multi-cart games and `#include` files

- **Multi-cart games** (carts that call `load("other_cart.p8")` or `load("#other_cart")`): convert every `.p8.png` in the set to `.p8` and place all of them in `data/p8/` using their expected filenames.
- **Multi-file development carts** using `#include`: place the `.lua`, `.txt`, or `.p8` files (including any subdirectories referenced by `#include sub/file.lua`) inside `data/p8/` alongside the main `.p8` cart.

---

## Checking what the Game Boy sees

Open the Quake console and run:

```text
cl_cmd p8_list
```

This prints every playable cartridge in `data/p8/`. If you accidentally dropped an unconverted `.p8.png` into `data/p8/`, the Game Boy logs a reminder in the console with the exact `extract` command to convert it:

```text
p8: skipped unextracted 'mygame.p8.png' (stock DarkPlaces cannot read binary PNGs; run 'node tools/pico-8/pico-8.mjs extract mygame.p8.png' or rebuild with build.sh -a)
```
