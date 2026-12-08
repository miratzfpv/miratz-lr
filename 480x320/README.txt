Miratz LR 480x320: long-range telemetry widget for EdgeTX, by Miratz FPV

Screen: 480 x 320
Radios: RadioMaster TX15, GX15; Jumper T15, T15 Pro, T22; Flysky ST16, PL18, PL18EV
Runs on a RadioMaster TX15.
Cards display only.
Needs EdgeTX 2.12.6 or newer (older EdgeTX can freeze the screen in flight;
there the widget shows an update note instead), GPS on the drone, CRSF telemetry.

Install
1. Back up the radio's SD card.
2. Copy the MIRATZLR folder (inside WIDGETS here) into the WIDGETS folder on
   the SD card. Copy MIRATZLR, not WIDGETS: on a Mac, Finder replaces a folder
   of the same name and the radio's other widgets would go. 15 files; keep
   the radio plugged in until the computer has ejected it.
3. On the radio: add a screen, choose the App mode layout, pick Miratz LR.
4. Widget settings: set Cells for this model.
5. Telemetry page: Discover new sensors, drone powered, props off.
6. Long-press the screen for interactive mode: LOCK POS, UNLOCK, MAX, and a big
   QR code when you tap the coordinates.

Updating: delete the old WIDGETS/MIRATZLR/img folder first, then copy. Keep
the .pos files: they hold each model's locked and last known position.
To remove: delete WIDGETS/MIRATZLR. The widget writes only into its own folder.

Orbitron font: SIL Open Font License 1.1 (MIRATZLR/OFL-Orbitron.txt).
Flight controller detection adapted from GPSQR (MIT), notice in logic.lua.
