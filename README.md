# Phone2Screen

Phone2Screen is an experimental open-source macOS-only utility for controlling an iPhone mirrored via native Screen Mirroring.

No iPhone app is part of the MVP.

## What it does

- Launches into a guided macOS onboarding flow
- Walks through pairing, Bluetooth keyboard support, AssistiveTouch setup, and native Screen Mirroring instructions
- Shows a placeholder mirror screen with an iPhone-shaped frame
- Advertises a Bonjour AirPlay receiver target and logs incoming connection attempts
- Captures taps, drags, keyboard events, and scroll events in the UI shell and prints normalized placeholder output to the console

## Current status

UI shell plus receiver discovery scaffolding.

Receiver foundation status:

- Advertised service types: `_airplay._tcp` and `_raop._tcp`
- Listener ports: `7000` and `49152`
- TXT records: placeholder AirPlay and RAOP records that are logged on startup
- iPhone listing: not yet verified in this environment
- When selected: the app currently logs the incoming connection attempt and keeps the mirror frame in placeholder mode
- Missing: integrated AirPlay receiver core, video decode/render, and production HID transport

## Receiver research

The strongest open-source receiver core candidate is UxPlay.

- UxPlay: GPLv3, active, supports AirPlay mirroring on macOS, and can forward decrypted video/audio to external renderers.
- RPiPlay: GPLv3, viable, but older and more Raspberry Pi oriented.
- shairplay: not enough for mirroring-first Phone2Screen; it is mostly a RAOP audio base with experimental FairPlay support.

See [`docs/receiver-research.md`](docs/receiver-research.md) for the integration notes.

## Planned implementation

- Integrate UxPlay as the AirPlay receiver core
- Build the BLE HID keyboard/mouse peripheral on macOS
- Bridge decoded frames into the Phone2Screen iPhone frame
- Keep AssistiveTouch as a manual iPhone setup step

## Final architecture

```text
Video: iPhone native Screen Mirroring / AirPlay -> Phone2Screen macOS receiver -> iPhone frame UI
Input: Mac input events -> Bluetooth HID -> iPhone AssistiveTouch
```

## Disclaimer

This project is experimental and not affiliated with Apple.
