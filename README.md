# Miratz LR

**A full-screen long-range telemetry widget for EdgeTX colour radios, by [Miratz FPV](https://www.youtube.com/@miratzfpv).**

Six big tiles you pick yourself, a Google Maps QR code of the drone's last position, a home arrow with bearing and distance, LQ and battery bars, and a records window, all in the Orbitron font. Made for long range, and for finding the drone after a crash.

![Cards display in flight, 800 × 480](screenshots/800x480-cards-flight.png)

I fly long range over Dalmatia and wanted one screen that shows what matters mid-flight and gets me back to the drone when things go wrong. So I made one. 🚁

Up top: the drone's coordinates, satellites, flight controller, mode and arm state. In the middle: six tiles you choose, plus a QR code that opens the drone's position in Google Maps on your phone. At the bottom: link and battery bars that turn amber and red when it's time to come home.

Lose the link and the screen keeps the last known position: coordinates, QR code and the arrow from home, with how old the last fix is. Tap **LOCK POS** to hold that position, so a bad fix after a crash can't move it. It is saved to the SD card, so it survives switching the radio off.

> **Status (2026-12-07): beta.** The 800 × 480 version runs on a RadioMaster TX16S MK3 with EdgeTX 2.12.6. The 480 × 320 version runs on a RadioMaster TX15. The 480 × 272 version runs in EdgeTX Companion 2.12.6's V16 simulator, without telemetry; it hasn't run on a real radio yet. Reports from other radios are welcome: open an issue with a photo.
>
> **Needs EdgeTX 2.12.6 or newer.** On older EdgeTX the screen can freeze in flight (see [Needs](#needs)); from 0.9.1 the widget shows an update note there instead.

## Versions

Copy only the version for your screen. Each holds only the pictures its screen uses, packed into a few sheets, so it is 11 to 18 files in all.

| Folder | Screen | Radios (screen size from EdgeTX 2.12.6) | Files | Status |
| --- | --- | --- | --- | --- |
| [`800x480`](800x480) | 800 × 480 | RadioMaster TX16S MK3 | 18 | runs on a TX16S MK3 |
| [`480x320`](480x320) | 480 × 320 | RadioMaster TX15, GX15; Jumper T15, T15 Pro, T22; Flysky ST16, PL18, PL18EV | 15 | runs on a TX15 |
| [`480x272`](480x272) | 480 × 272 | RadioMaster TX16S MK1/MK2; HelloRadioSky V16; Jumper T16, T18; FrSky X10, X12S; iFlight Commando 14; Senduwing H17 | 11 | beta: V16 simulator |

- **800 × 480:** the full design: the largest numbers, and a choice of the Cards or Dashboard display.
- **480 × 320:** Cards display. The top line becomes two rows (coordinates and satellites, then the status), and each bar's text sits above a thin bar.
- **480 × 272:** as 480 × 320, with a slightly smaller QR code so the home arrow and MAX keep a usable size. It needs the whole screen: App mode, or the top bar off.

## Two displays: Cards and Dashboard

The 800 × 480 version has two displays. Both show the same flight, records and recovery position.

| Cards (default) | Dashboard |
| --- | --- |
| ![Cards display](screenshots/800x480-cards-flight.png) | ![Dashboard display](screenshots/800x480-dashboard-flight.png) |
| Six tiles you choose, the QR code and home arrow always on screen, LQ and battery bars. | A speed gauge with this flight's top speed marked, the flight time and cell voltage, and FLIGHT, POWER and RADIO groups. When the link drops, the groups give way to the QR code and the home arrow. |

**To switch:** open the screen's setup on the radio, tap the Miratz LR zone, open its **widget settings** and set **Display** to Cards or Dashboard. The screen changes as soon as you leave the settings. Each screen remembers its own display, so you can add two screens, one with each.

The 480 × 320 and 480 × 272 versions have the Cards display only. Set to Dashboard, they still show Cards.

Not supported: 320 × 240 screens (RadioMaster GX10, Flysky PA01) and portrait screens (Flysky NV14, EL18, NB4+). On a screen or zone that's too small, the widget says so instead of drawing a broken layout.

## Features

**On the screen**

- Six tiles, each one any of 15 values: speed (3D, ground or air), top speed, vario, top vario, altitude, max altitude, distance from home, max distance, distance traveled, average cell voltage, mAh used, LQ, RSSI, satellites, flight time.
- Numbers, units and labels in Orbitron, drawn from small pictures (EdgeTX Lua can't load fonts). Digits keep their width, so values don't jump sideways.
- A QR code of the recovery position, always on screen. Scan it with a phone and Google Maps opens there.
- A home arrow, north up, from home (where you armed) to the drone, with bearing and distance. It doesn't turn as you turn, because the radio has no compass.
- An LQ bar with RSSI, and a battery bar per cell. A warning turns its tile and bar amber, critical turns them red.
- Three themes: House (orange and teal), Cyber (magenta and lime), Amber.
- Dashboard display (800 × 480 only): a speed gauge with this flight's top speed marked, and FLIGHT, POWER and RADIO groups.

**During and after a flight**

- Records per flight: max distance, distance traveled, max altitude, top speed, top vario, flight time. Tap **MAX** in interactive mode to see them.
- After disarming, the tiles show that flight's summary. Arming again clears it.
- Optional record sounds: a short pair of tones when you beat this flight's top speed, height or distance, and the value spoken if you choose "Tones + voice".
- Distance traveled is added up from GPS fixes while armed, ignoring GPS wander under 5 m and jumps that would mean over 540 km/h.

**When the link drops**

- Values turn grey, and the status shows LOST in red with the age of the last fix.
- The coordinates, QR code and arrow stay on the last known position.
- **LOCK POS** holds the coordinates and QR code on the drone's current position, so later GPS fixes (a bad fix after a crash, someone moving the drone) can't change it. **UNLOCK** asks first. The locked position is saved per model on the SD card.
- In interactive mode (long-press the screen), tap the coordinates for a big QR code that's easier to scan.

**Under the hood**

- Made for Betaflight. iNAV and ArduPilot are detected, so they never show wrong data. Telemetry over CRSF (ExpressLRS, Crossfire).
- Cell count from the voltage, or set per model.
- Stays under EdgeTX's per-call CPU limit in every view of the tests, which count every Lua instruction (at most 15,830 of 20,000).

| | |
| --- | --- |
| ![Interactive mode with a locked position](screenshots/800x480-cards-interactive-locked.png) | ![Records window](screenshots/800x480-records.png) |
| ![Link lost](screenshots/800x480-cards-link-lost.png) | ![Dashboard, link lost](screenshots/800x480-dashboard-link-lost.png) |
| ![Cyber theme](screenshots/800x480-cyber-flight.png) | ![Amber theme, battery warning](screenshots/800x480-amber-warning.png) |
| ![480 × 320](screenshots/480x320-cards-flight.png) | ![480 × 272](screenshots/480x272-cards-flight.png) |

The screenshots above are rendered from the widget's own code with simulated telemetry. [`480x272-v16-simulator.jpg`](screenshots/480x272-v16-simulator.jpg) is Companion's V16 simulator, without telemetry.

## Needs

- **EdgeTX 2.12.6 or newer.** Check the Version page in your radio's settings first. EdgeTX before 2.12.6 loses memory every time a Lua widget redraws part of its screen (fixed in 2.12.6 by [EdgeTX PR #7997](https://github.com/EdgeTX/edgetx/pull/7997)), and this widget redraws its numbers many times a second in flight. A TX15 on EdgeTX 2.12.0 froze its screen after a couple of minutes of flying (the quad still flew normally) and had to be powered off; this leak is the likely cause, not yet confirmed on that radio. From 0.9.1 the widget checks the version: on older EdgeTX it shows an update note and draws nothing else.
- A GPS on the drone, and telemetry over CRSF.
- For the voice in "Tones + voice": EdgeTX's voice pack on the SD card.

## Install

1. Back up your SD card.
2. Download the zip for your screen from [Releases](https://github.com/miratzfpv/miratz-lr/releases) and unzip it (or use the version's folder in this repository). Copy the `MIRATZLR` folder (inside `WIDGETS`) into the `WIDGETS` folder on the SD card. Copy `MIRATZLR`, not `WIDGETS`: on a Mac, Finder replaces a folder of the same name, and your other widgets would go. It is a handful of small files (about 0.3 MB), so the copy should take seconds. Keep the radio plugged in until the computer has ejected it.
3. On the radio: add a screen, choose the App mode layout (one zone, full screen) and pick **Miratz LR**.
4. In the widget's settings, set **Cells** for this model.
5. Telemetry page: **Discover new sensors** with the drone powered (props off).
6. Long-press the screen for interactive mode: LOCK POS, UNLOCK, the big QR code and MAX.

The full guide, with every setting, the sensor list and a bench check, is in [INSTALL.md](INSTALL.md).

**Updating:** delete the old `WIDGETS/MIRATZLR/img` folder first, then copy the new `MIRATZLR`. Keep the `.pos` files: they hold each model's locked and last known position. If your copy is older than the Display and Theme settings, set the widget settings again after updating: they moved, and the radio keeps them by position. A setting that shows a number instead of a word needs picking again from its list.

## Credits and licences

- **Orbitron** font: The Orbitron Project Authors, SIL Open Font License 1.1 (`OFL-Orbitron.txt`, in the widget folder).
- Flight controller and arm detection adapted from **[GPSQR](https://github.com/JoelFPV/GPSQR)**, MIT licence; the notice is in `logic.lua`.
- Miratz LR itself: [MIT licence](LICENSE).

Fly safe. See you in the air. ⛰️
