# Trackedge

A local menu bar utility for macOS 13 or later. Build with Xcode 15+ by opening Trackedge.xcodeproj and pressing Run, or run `./build.sh` with Apple command-line tools to make a universal, ad-hoc signed Trackedge.app. Run `swift test` with full Xcode selected.

Move Trackedge.app into Applications and open it. Click the hand and rectangle in the menu bar. Use Open System Settings to allow Trackedge under Privacy & Security → Accessibility. Reopen the popover after changing permissions. A rebuild may require renewing permission.

Slide one finger up the right edge for volume or the left for brightness. Hold Shift and Option for smaller steps. Slide across the top for keyboard lighting on supported Macs. Swipe the bottom for previous or next. Start between corners. By default the side strips stop at three quarters of the trackpad height. Assign double taps in Corners. For Do Not Disturb, create a shortcut called Toggle Focus or enter its name in Corners.

Use Control + Option + Command + Escape to pause. If the shortcut cannot register, Pointer Hold stays off. Reset Safety releases the cursor and reinitializes recognition. The recorder listens only inside Trackedge while recording. Synthesized shortcuts depend on system bindings.

Floating mode uses direct volume and display adjustment where available. System key fallback (including keyboard lighting) can also show the native display. DisplayServices is loaded dynamically. Media guard treats running browsers as potential players. Input volume fallback for mic mute restores the level in memory for that device during this session.

## Important Notices & Disclaimers

**Independent Open-Source Project:** Trackedge is an independent, community-developed open-source utility licensed under the MIT License. It is not affiliated with, endorsed by, or sponsored by Apple Inc. macOS and Magic Trackpad are trademarks of Apple Inc.

**Private macOS Framework Usage:** To read raw normalized contact coordinates along the trackpad perimeter, Trackedge dynamically loads Apple's private `MultitouchSupport.framework` at runtime (`dlopen`/`dlsym`). Because it uses a private framework, Trackedge cannot be distributed on the Mac App Store, and future macOS releases may alter or remove these internal APIs. If symbols are unavailable on a future macOS version, Trackedge degrades gracefully without crashing.

**Accessibility Permission & 100% Local Privacy:** Trackedge requests macOS Accessibility permission strictly to post native system media-key events (volume, brightness, media transport) and to optionally hold the cursor steady while actively sliding an edge. Trackedge never monitors keyboard input or mouse clicks, makes zero network requests, collects zero telemetry, and stores all preferences locally on your Mac. Press `⌃⌥⌘⎋` (Control + Option + Command + Escape) at any time to immediately pause Trackedge and disable its pointer-hold tap.

**Warranty Disclaimer (MIT):** THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
