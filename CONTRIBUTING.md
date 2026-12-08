# Contributing to Miratz LR

Thanks for helping. Reports from real radios are the most useful thing right now: the widget has run on a TX16S MK3 and a TX15, and every other radio in the list is untested.

## Report a problem

Open an issue with the **Bug report** form. Please include:

- **EdgeTX version**, from the Version page in your radio's settings. Miratz LR needs **2.12.6 or newer**: older EdgeTX loses memory as the numbers change and the screen can freeze in flight (see [Needs](README.md#needs)).
- Radio, screen size, and the Miratz LR version (the zip's name, or the top of `CHANGELOG.md`).
- Flight controller (Betaflight, iNAV or ArduPilot) and receiver (ExpressLRS, TBS Crossfire).
- What you saw, and a photo of the screen if you can. A screen that freezes or a "Script error" message: say how long into the flight, and whether the drone still responded.

## Tell us it works on your radio

Use the **Works on my radio** form. A photo of the widget on your screen is enough to move a radio from "untested" to "runs on a real radio" in the README.

## Ideas

Use the **Feature request** form. Say what you'd use it for in the air. The widget is for long-range and speed flying, and finding a downed drone, so ideas around that come first.

## Code changes

Each version folder (`800x480`, `480x320`, `480x272`) holds a complete copy of the widget, built from one development tree. If you change `main.lua` or `logic.lua`, make the same change in all three folders.

Before you open a pull request:

- Write Lua that **EdgeTX's Lua 5.3** runs: no `<const>`, `<close>` or other 5.4-only syntax.
- Keep each call well under EdgeTX's limit of **20,000 Lua instructions** per widget call, or the radio stops the widget with "CPU limit".
- Don't build or clear screen objects every frame: each new picture is read from the SD card and decoded, and before EdgeTX 2.12.6 every rebuild also leaked memory.
- Write to the SD card only when something changed.
- Test on a radio or in EdgeTX Companion's simulator (2.12.6 or newer), and say in the pull request which radio, screen size and EdgeTX version you used.
- **Props off** for any test with a powered drone.

By contributing, you agree that your work is released under the [MIT licence](LICENSE).

## Be kind

Everyone here follows the [Code of Conduct](CODE_OF_CONDUCT.md).
