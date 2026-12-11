# Game Boy cartridge mouse and keyboard

Raise the Game Boy as a player or open it while spectating. Choose **devkit-input** from the cartridge menu, or load it with `cl_cmd p8_load devkit-input`. Move the pointer over the LCD and try all three buttons, the wheel, and typing. The cartridge displays LCD coordinates, button masks and edges, the last wheel or motion event, and recent character codes. Press **M** to toggle mouse-to-controller mapping, **L** to toggle relative mouse mode, **D** to disable devkit input for two seconds, or **I** to log the current pointer position. Use **Ctrl+Tab** to open the Game Boy menu while the cartridge owns the right mouse button. Choose **Resume Game** or use **Ctrl+Tab** again to resume.

## PICO-8 interface

| Cartridge API | Game Boy behavior |
| --- | --- |
| `poke(0x5f2d, flags)` | Bit 0 enables devkit input. Bit 1 maps left, right, and middle mouse to `btn(5)`, `btn(4)`, and `btn(6)` while enabled. Bit 2 switches to captured relative motion. The register reads back the written byte and clears on `reset()` or a new cartridge. |
| `stat(30)`, `stat(31)` | Reports queued text and consumes one PICO-8 character at a time. An empty queue returns an empty string. Backspace, Delete, Tab, and Enter emit editing characters. Shifted A–Z emit PICO-8 glyphs 128–153, as in Education 0.2.7. A queue of 64 characters keeps the oldest events when full. |
| `stat(32)`, `stat(33)` | Coordinates on the LCD from intersecting the mouse ray with the current screen plane. Until DarkPlaces reports an absolute pointer position, or while relative mode is active, the ray starts at the center of the rendered view. Coordinates can fall outside the LCD, especially when the spectator picture-in-picture is away from the view center. |
| `stat(34)` | Held mouse buttons with left = 1, right = 2, and middle = 4. |
| `stat(36)` | Signed vertical wheel steps accumulated since the last cartridge step. Repeated reads during that step see the same value. |
| `stat(38)`, `stat(39)` | Relative DarkPlaces mouse motion in host pixels, accumulated once per cartridge step while bit 2 is set. |

Section 6.13 of the manual documents the flags and primary stat codes. A local Education 0.2.7 probe confirmed the text queue and empty return type, shifted character codes, left/right/middle mapping, wheel reads, and reset. DarkPlaces does not expose horizontal wheel through this input path, so `stat(35)` stays zero. The manual leaves `stat(37)` undocumented and the Game Boy returns zero there. [PICO-8 0.2.7 manual](https://www.lexaloffle.com/dl/docs/pico-8_manual.html)

Input is local to the raised Game Boy. Opening a menu, lowering the device, or changing cartridges clears buffered text and mouse state. Returning to a cartridge requires a fresh click. The engine's existing movement and jump bindings can still drive the cartridge D-pad and O button. Escape opens the Quake menu. The spectator's P and C shortcuts are available when the cart relinquishes text input, and the view can also be changed from the Game Boy menu.

Only events exposed by DarkPlaces can reach the cartridge. Joysticks and gamepads already bound to Quake controls can drive the same six controller buttons, with no raw axes, per-device identity, or independent player slots provided by devkit mode. The API exposes text characters and mouse events, with no raw keyboard scancodes, additional mouse buttons, horizontal scrolling, or touch gestures. The Game Boy also has no external GPIO pins, serial peripherals, or host device connections.
