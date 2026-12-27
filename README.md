<div align="center">

# Trackedge

A lightweight, 100% local, open-source macOS menu bar utility that turns trackpad edges and corners into native system controls.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-25262a?style=flat-square)
![Universal arm64 and x86_64](https://img.shields.io/badge/Universal-arm64%20%2B%20x86__64-25262a?style=flat-square)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-25262a?style=flat-square)
[![License MIT](https://img.shields.io/badge/License-MIT-25262a?style=flat-square)](./LICENSE)
![0 dependencies](https://img.shields.io/badge/Dependencies-0-25262a?style=flat-square)

[Demo](#demo) · [Features](#features) · [Safety & Privacy](#safety--privacy) · [Install](#install-for-users) · [Build from Source](#build-from-source-developers) · [FAQ](#faq) · [Disclaimers](#important-notices--disclaimers) · [Website](./site/)

<!-- [REPLACE: LANDING_PAGE_URL] Replace the Website destination after deploying site/. -->

</div>

## Demo

<!-- [REPLACE: GITHUB_ATTACHMENT_URL] Replace this entire comment with the bare https://github.com/user-attachments/assets/<uuid> on its own line. -->

[![Watch the Trackedge demo showing a volume slide on the right edge](./site/assets/demo-poster.jpg)](./site/assets/demo.mp4)

**[Open the 22-second demo file](./site/assets/demo.mp4)** · [English captions](./site/assets/demo.vtt)
<!-- [REPLACE: DEMO_PAGE_URL] After deployment replace both file links above with the site URL ending in #demo. -->
<!-- Optional silent teaser: place a GIF under 10 MB in site/assets and use Markdown image syntax here. -->
<!-- If a longer cut is produced, link the 75–90 second version here. -->

## Features

**Use one edge, two, or all four.** In **Edges**, set each side independently to Volume, Brightness, Keyboard light, Media or Off. Swap left and right at any time. Slide up or right to increase a level, down or left to decrease it.

```text
             (0,1)         Top          (1,1)
                 ┌────┬─────────────┬────┐
                 │ TL │             │ TR │
                 ├────┘             └────┤
            Left │    Point and scroll   │ Right
                 ├────┐             ┌────┤
                 │ BL │             │ BR │
                 └────┴─────────────┴────┘
             (0,0)        Bottom        (1,0)
```

Normalized x and y run from 0 to 1. Corners take priority. Start between corners, inside the active area.

| Edge | Default | Gesture |
| --- | --- | --- |
| Right | Volume | Slide for 16 standard steps or hold ⇧⌥ for 64 finer steps where supported. |
| Left | Built-in brightness | Slide to adjust the display. Swap sides if you prefer. |
| Top | Keyboard light | The option hides if backlight hardware isn't detected. Top remains assignable. |
| Bottom | Media | Swipe right or up for next, left or down for previous. One change per swipe. Optional double-tap toggles Play/Pause on any Media edge. |

- **Corners** start disabled. Double-tap for speaker or mic mute, playback, track changes, Mission Control, Spotlight, Lock Screen, Show Desktop, screenshot, a Focus Shortcut or a recorded key combination. Sensitive actions require session approval.
- **Tuning** includes edge width, sensitivity, haptics, precise steps, Fn or Option guard, Pointer Hold and native, floating or combined feedback. Choose Full, Bottom ¾ (default), Bottom ½ or Bottom ¼ for the vertical edges.
- **Devices** include built-in MacBook trackpads and external Magic Trackpads over USB or Bluetooth, with reconnection handling. Palm and multi-finger input cancels recognition. Appearance and launch at login are optional.
- **Calibration** takes about 20 seconds by design. Rest your palms, touch both edges, slide and double-tap a corner. Review and save or reset.
  Normal actions and Pointer Hold stop during calibration. Samples stay in memory. Only derived settings and local device digests persist, for up to 16 profiles. Unidentified pads may share a profile.

## Safety & Privacy

| Item | v1.0.0 |
| --- | --- |
| Idle CPU | Target < 0.1% · [REPLACE: MEASURED_IDLE_CPU] |
| Idle RAM | Target < 25 MB · [REPLACE: MEASURED_IDLE_RAM] |
| Network | No app networking code. Target 0 bytes · [REPLACE: MEASURED_NETWORK_BYTES] |
| Dependencies | 0 third-party packages, WebViews or Electron components |
| Binary | Universal arm64 + x86_64 · `LSUIElement = true` · no Dock icon |

1. **Movement only.** The event tap registers `mouseMoved` and `leftMouseDragged` only. Keys and clicks stay outside its mask.
2. **Atomic gate.** Movement passes through if the deadline has expired or the lock is busy.
3. **Watchdog.** A 100 ms check backs up the 250 ms stale-frame deadline and eight-second no-step limit.
4. **Recovery.** If macOS disables the tap, recovery is queued outside the event callback.
5. **Emergency pause.** Press **⌃⌥⌘⎋** (Control + Option + Command + Escape). If registration fails, Pointer Hold stays off. Use the menu to pause.

**Inspect before you run.** Read the [source](./Sources/), [release workflow](./.github/workflows/build.yml) and [security notes](./SECURITY.md). See [QA](./QA.md) for measurement procedures.

## Install (For Users)

1. **Download and verify.** Get `Trackedge-v1.0.0.zip` and `SHA256SUMS.txt` from [Releases](https://github.com/div8k/Trackedge/releases) when available. If there is no release yet, use the source instructions below. With both files in Downloads, check for `OK`, unzip and move **Trackedge.app** to **Applications** for reliable login startup.

   ```sh
   cd ~/Downloads && shasum -a 256 -c SHA256SUMS.txt
   ```
   <!-- [REPLACE: SHA256] Use only the hash from the published v1.0.0 ZIP. -->

2. **Open a trusted copy.** Ad-hoc builds may trigger Gatekeeper. For a verified download from a source you trust, use **System Settings → Privacy & Security → Open Anyway** if offered. [Apple’s guidance](https://support.apple.com/en-us/102445). Never override a damage or malware warning.

   <details><summary>Terminal alternative for a verified copy</summary>

   This removes quarantine and bypasses a macOS security check. Only use it after verifying the app and its origin.

   ```sh
   xattr -dr com.apple.quarantine /Applications/Trackedge.app
   ```
   </details>

3. **Grant control manually.** Open Trackedge. The welcome opens once. Look for the hand icon in the menu bar and select **Open System Settings**. Under **Privacy & Security**, enable Trackedge only if you trust it.

   | macOS | Permission |
   | --- | --- |
   | 13–26 | Accessibility |
   | 27.0–27.2 | Device Control and Data Access |
   | 27.3+ | System & App Protection Override for app control. Accessibility is separate. A menu bar Live Activity may appear. [Apple’s overview](https://support.apple.com/en-us/149699) |

The app targets macOS 13+. Apple silicon Macs can run supported versions through macOS 27. Compatible Intel Macs go through macOS 26 Tahoe. [Apple’s compatibility list](https://support.apple.com/en-us/127255). Private API support varies.

**Pause at any time with ⌃⌥⌘⎋.**

## Build From Source (Developers)

Select Xcode 15 or newer. Run the [Swift package](./Package.swift) tests, then open the [Xcode project](./Trackedge.xcodeproj) and press Run on the Trackedge scheme.

```sh
git clone https://github.com/div8k/Trackedge.git Trackedge && cd Trackedge
swift test
open Trackedge.xcodeproj
```

For a universal build, run `./build.sh` and check the app at the printed path with `lipo -info Trackedge.app/Contents/MacOS/Trackedge`. A local build still needs macOS permissions.

<details><summary>Project layout · 13 Swift app files and 3 test files</summary>

```text
Sources/Trackedge/
  TrackedgeApp.swift         Menu bar, routing and emergency pause
  Info.plist                 Agent mode, version and minimum OS
  Core/
    CalibrationProfile.swift Device profiles and calibration math
    GestureStateMachine.swift  Contact recognition
    HapticEngine.swift       Trackpad feedback
    MultitouchBridge.swift   Dynamic symbols and device lifecycle
    PointerFreezer.swift     Movement-only event tap
    SafetyWatchdog.swift     Deadlines and emergency hotkey
    SystemController.swift   System controls and action dispatch
  UI/
    CalibrationView.swift    Guided calibration
    HUDWindow.swift          Floating feedback
    MenuBarPopover.swift     Edge, corner, tuning and system controls
    OnboardingView.swift     Welcome and permission guidance
    SettingsStore.swift      Local preferences and approvals
Tests/TrackedgeTests/
  CalibrationTests.swift     Profile validation and switching
  GestureStateMachineTests.swift  Synthetic gestures and mappings
  SafetyTests.swift          Input safety, setup and settings
site/                        Static landing page and launch video
```

</details>

## FAQ

<details><summary>I launched Trackedge and nothing appeared</summary>

Click the hand icon in the menu bar. The welcome opens once. Agent mode keeps Trackedge out of the Dock.
</details>

<details><summary>macOS says Trackedge is damaged or cannot be verified</summary>

Discard a damaged copy or one that fails checksum verification. Download again from the project. For an unverified developer warning on a trusted copy, see the Open Anyway instructions above.
</details>

<details><summary>Permission is checked but edges stopped responding after an update</summary>

Try System → Reset Safety. If needed, quit, remove the old entry with − in Privacy & Security, add the new Applications copy with + and reopen it.
</details>

<details><summary>Why is Top Edge missing?</summary>

Keyboard light is unavailable if Trackedge cannot detect compatible hardware. Assign another action to Top. Detection can vary on external keyboards.
</details>

<details><summary>Why didn't a bottom double-tap open Apple Music?</summary>

Assign Media and enable double-tap. The Play/Pause launch guard defaults on. It looks for a known player or a browser plus system audio activity. A paused tab can be missed, and unrelated sounds can count.
</details>

<details><summary>How do I immediately pause or reset?</summary>

Press ⌃⌥⌘⎋ or use Pause in the menu. System → Reset Safety releases Pointer Hold and resets recognition without erasing assignments.
</details>

## Important Notices & Disclaimers

**Independent project.** Trackedge is free, open source and MIT licensed. It is not affiliated with, endorsed by or sponsored by Apple Inc. Mac, MacBook, macOS and Magic Trackpad are trademarks of Apple Inc.

**Private APIs.** Trackedge uses `dlopen` and `dlsym` to load `MultitouchSupport.framework` for contacts and haptics. Floating brightness can use DisplayServices. Private APIs preclude Mac App Store distribution. Missing required symbols disable gestures. Future OS or ABI changes can still break functionality.

**Privacy.** Control permission enables media keys, shortcuts and optional Pointer Hold. Trackedge keeps preferences on this Mac, has no network client or telemetry and saves no raw touch frames or key history. Explicitly recorded combinations are stored as assignments. Apple Shortcuts can independently operate other apps or use the network. Choose workflows you trust. Press ⌃⌥⌘⎋ to pause.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Contributing, Security & License

Read [Contributing](./CONTRIBUTING.md) before opening an [issue](https://github.com/div8k/Trackedge/issues).
Report vulnerabilities privately using [Security](./SECURITY.md). Released under the [MIT License](./LICENSE).
