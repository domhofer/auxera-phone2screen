# Phone2Screen

Phone2Screen is an experimental open-source macOS-only utility for controlling an iPhone mirrored via native Screen Mirroring.

No iPhone app is part of the MVP.

## What it does

- Launches into a guided macOS onboarding flow
- Walks through pairing, Bluetooth keyboard support, AssistiveTouch setup, and native Screen Mirroring instructions
- Shows an iPhone-shaped mirror screen that receives decoded video from the vendored AirPlay receiver core
- Launches the vendored UxPlay receiver core so the Mac can appear as a Screen Mirroring target
- Captures taps, drags, keyboard events, and scroll events in the UI shell and prints normalized input logs to the console

## Current status

UI shell plus vendored receiver-core integration.

Receiver foundation status:

- Vendored receiver core: `ThirdParty/UxPlay`
- Receiver launch path: `uxplay` is built from source and copied into the app bundle at build time
- AirPlay discovery: provided by UxPlay using the real Bonjour / mDNS AirPlay service records
- Video bridge: UxPlay forwards decrypted video over RTP to a local ffmpeg decoder, which feeds the iPhone frame in SwiftUI
- iPhone listing: not verified on a physical device from this environment
- When selected: UxPlay should log the incoming AirPlay connection attempt, and the app should render frames once the mirror session starts
- Still missing: production Bluetooth HID transport and physical-device verification of the full end-to-end flow

## Receiver research

The strongest open-source receiver core candidate is UxPlay.

- UxPlay: GPLv3, active, supports AirPlay mirroring on macOS, and can forward decrypted video/audio to external renderers.
- RPiPlay: GPLv3, viable, but older and more Raspberry Pi oriented.
- shairplay: not enough for mirroring-first Phone2Screen; it is mostly a RAOP audio base with experimental FairPlay support.

See [`docs/receiver-research.md`](docs/receiver-research.md) for the integration notes.

## Planned implementation

- Harden the BLE HID keyboard/mouse peripheral on macOS
- Improve the RTP-to-frame bridge and rotation handling
- Verify discovery and mirroring on a real iPhone
- Keep AssistiveTouch as a manual iPhone setup step

## Final architecture

```text
Video: iPhone native Screen Mirroring / AirPlay -> UxPlay receiver core -> local ffmpeg decode -> Phone2Screen iPhone frame UI
Input: Mac input events -> Bluetooth HID -> iPhone AssistiveTouch
```

## Disclaimer

This project is experimental and not affiliated with Apple.
