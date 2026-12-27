# Trackedge

Turn the edges of your Mac trackpad into volume, brightness, keyboard lighting and media controls. Trackedge lives in the menu bar, works locally and requires macOS 13 or later.

## Install for users

1. Download the app ZIP from [Releases](https://github.com/div8k/Trackedge/releases) when available. Unzip it and drag **Trackedge.app** to **Applications**. If there is no app ZIP yet, use the developer instructions below.
2. Open Trackedge from Applications. Builds are currently ad-hoc signed. If macOS asks for verification, check the source first. Only for a build you trust, use **System Settings → Privacy & Security → Open Anyway** if offered. See [Apple’s instructions](https://support.apple.com/en-us/102445). Never override a malware warning.
3. The welcome opens once. Click **Open System Settings**, then allow Trackedge manually in **Privacy & Security**. Use **Accessibility** on macOS 13–26, **Device Control and Data Access** on 27.0–27.2 or **System & App Protection Override** on 27.3 and later. Grant only access you trust. A menu bar Live Activity may appear when Trackedge controls an app. See [Apple’s permission guide](https://support.apple.com/en-us/149699).

Look for the green check. To return, click the hand-and-rectangle icon in the menu bar. Trackedge has no Dock icon. The first slide that sends an adjustment briefly changes the icon to a checkmark.

Try sliding up the right edge for volume or the left edge for brightness. Start between corners in the lower three quarters of the pad. Press **Control + Option + Command + Escape** to pause. If that shortcut is unavailable, Pointer Hold stays off and you can pause from the menu.

If the menu reports Pointer Hold unavailable after an update, try **Reset Safety**. If that fails, quit Trackedge, remove its old entry with **−** in the permission pane above, add the copy in Applications with **+**, and open it again.

A future Developer ID signed and notarized release would simplify verification. A Homebrew cask could simplify installation. Neither is currently offered, and a cask by itself would not replace notarization.

## Controls

- Hold Shift and Option for smaller increments. On supported Macs, the top edge controls keyboard lighting. Swipe left or right across the bottom for previous or next. Double-tap Play is optional. The Play/Pause guard accepts a known player or a browser with active audio output. A notification sound while a browser is open can still fool it.
- All four corners start disabled. In **Corners**, choose an action and double-tap in the same corner. For Do Not Disturb, create an Apple Shortcut called **Toggle Focus** or enter your own workflow name.
- The first use of a sensitive corner binding asks for approval. Check the actual action, key combination or workflow. Approval lasts until quit or reassignment. Double-tap again to run it. Shortcuts can operate other apps or access the network independently. Choose only workflows you trust.
- Microphone mute affects the current default input. Recheck mute after switching devices. When hardware mute is unavailable, Trackedge can restore only a level it saved for that input during this session. Otherwise use Sound settings.
- Floating mode uses direct volume and built-in display adjustment when available. Media-key fallback may also show the system indicator.

## Optional trackpad calibration

Select **Calibrate This Trackpad** in setup or Tuning. Choose the pad if more than one is connected. Rest your palms for three seconds, touch both sides, slide vertically and double-tap one corner. Review the suggestions and save or reset. Actions and Pointer Hold are disabled while calibrating. Cancel, closing the menu, pausing, sleep or a device refresh discards the run.

Saved profiles override width and step distance for the matching pad. Active area still limits vertical reach. Trackedge stores at most 16 profiles on this Mac, replacing the oldest saved profile first. Devices without a usable ID may share a fallback profile. A driver or connection change can require recalibration.

## Build from source for developers

Open **Trackedge.xcodeproj** in Xcode 15 or newer and run the Trackedge scheme. Tests belong to the Swift package. Run the following in the repository root with Xcode selected.

```sh
swift test
./build.sh
```

The script stages a fresh universal app for Apple Silicon and Intel, then verifies its ad-hoc signature. It preserves an existing Trackedge.app and prints the new path in that case. See [QA.md](QA.md) for validation steps.

## Important notices

**Independent project.** Trackedge is [MIT licensed](LICENSE) and is not affiliated with, endorsed by or sponsored by Apple Inc. macOS and Magic Trackpad are Apple trademarks.

**Private frameworks.** Trackedge dynamically loads MultitouchSupport for normalized trackpad contacts and DisplayServices for optional floating brightness. Private API changes can break functionality, including when symbol names stay the same. Missing required touch symbols disable gestures. This project is unsuitable for Mac App Store distribution.

**Accessibility and privacy.** Trackedge uses Accessibility for system media keys, keyboard shortcuts and optional Pointer Hold. The movement tap never registers click or keyboard events. The keyboard recorder listens locally while you explicitly record a binding. Trackedge stores preferences on this Mac, does not persist touch frames, and includes no network client or telemetry.

**Warranty.** The software is provided “as is” without warranty. See the [MIT license](LICENSE) for full terms.
