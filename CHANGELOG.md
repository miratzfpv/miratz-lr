# Changelog

## 0.9.2 beta (2026-12-09)

- **No more multi-second screen stalls.** On a TX16S MK3 with EdgeTX 2.12.6, 0.9.1 could hold up the radio's screen for seconds: a screen switch, or the USB prompt when plugging in, sometimes waited a long time. The widget deleted and rebuilt about 90 small pictures a second as its numbers changed, and the radio's Lua memory cleanup then took seconds. In a bench test the longest it took was 16 s. 0.9.2 makes its pictures once and moves them when the text changes.
- Measured on the same radio, in a 37-minute bench test with a simulated flight on a loop:
  - longest gap between screen frames: 16.3 s with 0.9.1, 0.8 s with 0.9.2 (that one came when the test switched display and theme, which a flight doesn't do)
  - a full Lua memory cleanup: 0.84 s typical with 0.9.1 and up to 16 s, now 0.04 s typical and at most 0.5 s
  - Lua memory in use: 950 kB, now 657 kB
  - no memory loss over the run (PASS)
- Nothing changes on screen or in the settings. The pictures are the same as 0.9.1: to update from 0.9.1, copying the new `main.lua` and `logic.lua` over the old ones is enough.
- Tested on the TX16S MK3 (800 × 480). The 480 × 320 and 480 × 272 versions have the same change and pass the same host tests; they haven't had the bench test on a radio yet.

## 0.9.1 beta (2026-12-08)

- **Needs EdgeTX 2.12.6 or newer.** EdgeTX before 2.12.6 loses memory every time a Lua widget redraws part of its screen (fixed in 2.12.6 by [EdgeTX PR #7997](https://github.com/EdgeTX/edgetx/pull/7997)). This widget redraws its numbers many times a second in flight. A TX15 on EdgeTX 2.12.0 froze its screen after a couple of minutes of flying with 0.9.0 and had to be powered off (the quad still flew normally); this leak is the likely cause, not yet confirmed on that radio. On EdgeTX older than 2.12.6 the widget now shows a note asking you to update, and draws nothing else. It still keeps the drone's last position saved on the SD card. If you run 0.9.0 on an older EdgeTX, update EdgeTX or take the widget off your screens.

## 0.9.0 beta (2026-12-07)

First public version.

- Three versions: 800 × 480 (TX16S MK3), 480 × 320 (TX15 and others) and 480 × 272 (TX16S MK2, V16 and others), each with only the pictures its screen uses, packed into a few sheets: 18, 15 and 11 files (earlier test builds had 585 to 1223 single pictures and took up to 18 minutes to copy).
- Cards display on every version; Dashboard display on 800 × 480.
- LOCK POS and UNLOCK hold or release the recovery position (earlier test builds called them PIN and CLEAR PIN). Locked positions saved by those builds are kept.
- A note instead of a broken layout on zones smaller than 440 × 250.
- The Dashboard follows the theme (House, Cyber or Amber): its gauge, headings, KM/H, units, rules and cell blocks were always House's teal and orange.
- Buttons are drawn like the cards: the card colour, a thin outline in the theme's accent, and the accent while you hold one. EdgeTX's own buttons always had the radio theme's thick border and a focus frame.
- Every button works on a slow tap: it acts when you lift your finger. Before, EdgeTX treated a press of about 0.4 s as a long press and ignored the tap, so MAX, LOCK POS and the others sometimes seemed not to react.
- Settings in a new order: Display (Cards or Dashboard, was Front) and Theme (House, Cyber or Amber, was Colours) first, then Cells, Speed type, Record sounds, the six tiles and the warning levels. The radio keeps widget settings by position, so a screen set up with an earlier test build needs its settings set again (a setting showing a number instead of a word is one of them).
