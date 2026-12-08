# Security policy

Miratz LR is a display widget. It reads telemetry, draws it and saves the drone's last position to the radio's SD card (`WIDGETS/MIRATZLR/*.pos`). It never sends anything, and it doesn't change model settings, mixes or outputs.

## Supported versions

Only the latest release gets fixes. It needs EdgeTX 2.12.6 or newer.

## Report a problem privately

If you find something that could put a flight, a drone or a person at risk, for example the widget stopping the radio's screen or touch from responding, or the saved recovery position being wrong or lost, email **miratzfpv@gmail.com** with "Miratz LR security" in the subject. Please don't open a public issue for it first.

Include the radio, the EdgeTX version, the Miratz LR version and how to make it happen. Once it is fixed, the fix goes into a new release and the changelog says what it was.

For everything else, open a normal issue.
