# Installing Miratz LR

For EdgeTX colour radios on **EdgeTX 2.12.6 or newer** (made and tested on 2.12.6). Check the Version page in your radio's settings first: older EdgeTX loses memory as the numbers change and the screen can freeze in flight, so there the widget shows an update note instead. Allow 10 minutes. **Do it yourself, with the drone's props off.**

Menu names below are the ones EdgeTX's colour screens use. If a name on your radio differs slightly, choose the closest one. The steps stay the same.

## 0. Pick your version

There is one version per screen size, each with only the pictures that screen uses: the folders `800x480`, `480x320` and `480x272` in this repository.

| Folder | Screen | Radios | Files | Copy time* |
| --- | --- | --- | --- | --- |
| `800x480` | 800 × 480 | RadioMaster TX16S MK3 | 18 | 16 s (measured) |
| `480x320` | 480 × 320 | RadioMaster TX15, GX15; Jumper T15, T15 Pro, T22; Flysky ST16, PL18, PL18EV | 15 | under 30 s (estimate) |
| `480x272` | 480 × 272 | RadioMaster TX16S MK1/MK2; HelloRadioSky V16; Jumper T16, T18; FrSky X10, X12S; iFlight Commando 14; Senduwing H17 | 11 | under 30 s (estimate) |

\* 800 × 480: measured on the TX16S MK3 over USB (macOS, 2026-12-07). The others are worked out from the 0.87 s a file measured there; the files are small (0.3 MB in all). Other radios may be faster or slower. The pictures are packed into a few sheets, so each version is a handful of files.

The 800 × 480 version runs on a TX16S MK3, and the 480 × 320 version on a RadioMaster TX15. The 480 × 272 version runs in Companion's HelloRadioSky V16 simulator, without telemetry. It hasn't run on a real radio yet.

320 × 240 screens (RadioMaster GX10, Flysky PA01) and portrait screens aren't supported.

## 1. Back up the SD card

1. Plug the radio into the computer with USB and choose **USB Storage (SD)** on the radio.
2. Copy the whole SD card to a dated folder on the computer, for example `~/Documents/radio-backup-2026-12-07/`.

To undo everything later, delete `WIDGETS/MIRATZLR` from the SD card. The widget writes only into its own folder (a `.pos` file per model with its locked and last known position).

## 2. Copy the widget

1. Open your version's folder, then its `WIDGETS` folder. Inside is `MIRATZLR`.
2. Copy that **`MIRATZLR` folder** into the `WIDGETS` folder on the SD card. Copy `MIRATZLR`, not `WIDGETS`: on a Mac, Finder replaces a folder of the same name, and the radio's other widgets would go.
   - It holds `main.lua`, `logic.lua`, `glyphs.lua`, the font's licence `OFL-Orbitron.txt`, `sheets.lua`, and the `img` folder. Every number, unit and word on the screen is drawn from the Orbitron pictures packed into the sheets in `img`.
   - Keep the radio plugged in until the computer has finished and ejected it. If the copy stops halfway, copy again: only what is missing needs to go.
3. Updating an earlier copy: delete the old `WIDGETS/MIRATZLR/img` folder first, then copy. That way no pictures from another version are left behind (earlier test builds had over a thousand single pictures there). Keep the `.pos` files in `MIRATZLR`: they hold each model's locked and last known position. Coming from a version before the Display and Theme settings: the settings moved, and the radio keeps them by position, so open the widget settings on each screen and set them again. Until you do, Display, Theme, Speed type and Record sounds may show a number instead of a word: pick a word from the list. Removing the widget and adding it again also gives clean defaults.
4. Leave out any `.pos` or `.luac` file. Those come from the simulator. The radio makes its own.
5. Eject the drive on the computer, then unplug the cable.

## 3. Add the screen

Do this for each model you fly long range.

1. Open the model's **screen setup** and **add a new screen**.
2. Choose the **App mode** layout (one zone, full screen).
3. Switch off the top bar, flight mode, sliders and trims if the layout offers them. This gives the widget the most room. On a 480 × 272 screen this is needed: with the top bar on, the widget shows a note asking for more room instead of the screen.
4. Tap the zone and pick **Miratz LR**.

## 4. Widget settings

Open the widget's settings from the same screen.

- **Display:** Cards (default) or Dashboard.
  - **Cards:** six tiles, the QR code and the home arrow, the LQ and battery bars.
  - **Dashboard:** a telemetry-overlay look: a speed gauge with the flight time and cell under it, and FLIGHT, POWER and RADIO groups. When the link is lost, the groups give way to the QR code of the last position and the home arrow. In interactive mode, LOCK POS, UNLOCK, MAX and BACK are in the top bar. Only the 800 × 480 version has it; the others keep Cards.
- **Theme:** House, Cyber or Amber.
- **Cells: set this for every model** (for example 4 for a 4S quad). Leave it at 0 to have the widget guess when telemetry connects.
  - The widget guesses only when one cell count from 1S to 6S fits 3.5–4.35 V a cell.
  - Otherwise the tile shows **PACK V** and the bar shows **Cells?**.
  - A flat 4S plugged in at 13.0 V (3.25 V a cell) looks like a full 3S (4.33 V a cell), so a set value is always safer.
- **Speed type:** what the speed tile and the top speed show.
  - **3D** (default): ground speed and climb or sink combined.
  - **Ground:** ground speed only.
  - **Air:** iNAV only, with a pitot tube or its virtual pitot. Betaflight sends no airspeed, so the tile shows `--`.
- **Record sounds:** Off, Tones (default) or Tones + voice.
  - A short rising pair of tones when you beat this flight's top speed (high), height (middle) or distance from home (low).
  - It sounds only after you had dropped back from the old peak (10 km/h, 10 m or 50 m) and then passed it, so a long climb doesn't beep all the way up. Nothing under 40 km/h, 20 m or 200 m.
  - Tones + voice also speaks the new value (needs the voice pack on the SD card).
- **Tile 1–6:** the defaults are:
  - Top row: 3D speed, Traveled, Altitude.
  - Bottom row: Flight time, Avg cell, Vario.

  Any of the 15 values can go in any tile. The top speed and the farthest distance from home are in the MAX window. The distance from home right now is under the map.
- **Battery amber / Battery red:** volts a cell × 100. The defaults, 350 and 330, mean 3.50 V and 3.30 V.
- **LQ amber / LQ red:** link quality in %. The defaults are 70 and 50. A 0 counts as unset and gives the defaults, so LQ warnings can't be switched off by accident.

## 5. Find the sensors

1. Power the drone, **props off**, with the receiver bound.
2. In the model's **Telemetry** page, choose **Discover new sensors** and wait until the list stops growing.
3. Check that these appear. Each one the widget uses is listed with what is missing without it.

| Sensor | Used for | Without it |
| --- | --- | --- |
| `FM` | flight controller, mode, armed | no arm detection, so no home, records or summary |
| `GPS` | coordinates, QR code, home, distance, distance traveled | no position |
| `Sats` | home needs 6 or more | home is never set |
| `GSpd` | speed, top speed | no speed |
| `VSpd` | vario, top vario, 3D speed | 3D speed is ground speed only |
| `ASpd` | speed type Air (iNAV with a real or virtual pitot) | airspeed shows `--` |
| `Alt` (or `GAlt`) | altitude, max altitude | no altitude |
| `RxBt` | battery tile and bar | no battery |
| `Capa` | mAh used | that tile stays empty |
| `RQly`, `1RSS`, `2RSS` | link bar, LQ and RSSI tiles | no link bar |
| `Curr` | CURRENT on the Dashboard | shows `--` |
| `TPWR` | TX POWER on the Dashboard | shows `--` |
| `RSNR` | SNR on the Dashboard | shows `--` |

TX BAT on the Dashboard is the radio's own battery (`tx-voltage`), not a sensor.

`VSpd` comes from Betaflight only if the build has vario support and a baro or GPS. One-antenna receivers send `2RSS` as 0, and the widget ignores that.

## 6. Bench check (props off)

1. Arm the drone on the bench. The status line should read **ARMED** with the flight mode.
2. When the GPS has a fix, the coordinates fill in. Home is set only with 6 or more satellites. Scan the small QR code with a phone: it should open Google Maps at the bench.
3. Disarm. The status reads **SUMMARY** with the flight time.
4. **Long-press** the screen for interactive mode, and check each control:
   - **LOCK POS** beeps and adds "LOCKED" to the coordinates: the coordinates and QR code stay on that position, whatever the GPS sends next.
   - **UNLOCK** asks Yes/No first, then the coordinates follow the drone again.
   - Tapping the **coordinates** opens a big QR code. **CLOSE** shuts it.
   - Tapping **MAX** opens the records window (max distance, traveled, max altitude, top speed, top vario, flight time). A tap anywhere closes it.
   - **BACK** returns to the normal screen.
5. Unplug the drone. Shortly after, the status turns red: **LOST**, with the age of the last fix. The coordinates and QR code stay on the last position.

If the screen shows boxes and bars but no text or numbers, or "No data" boxes, the `img` folder or `sheets.lua` didn't copy completely: copy `MIRATZLR` again. If it shows a note asking for more room, see step 3. If it shows a Lua error instead, take a photo of it.
