# Verification record

The manual checklist below describes acceptance criteria, not completed hardware tests.

- The v1.0.0 candidate passed 75 XCTest methods on Apple silicon with Xcode 27.3 (27C47) and Swift 6.4.4. Plain, parallel, Address Sanitizer and Thread Sanitizer runs succeeded. Each sanitizer used a fresh build directory. The Xcode project contains only the app, so UBSan was not run.
- Complete Swift concurrency type checking, the Debug build, static analyzer and universal Release build passed. Xcode skipped AppIntents metadata because the app does not use that framework. The ad-hoc signature verified after extracting the ZIP. Both slices passed the workflow’s direct linkage, symbols and entitlement checks.
- The 2.3M bundle size on disk says nothing about RAM. A simulated trust and slide test showed the welcome once in a traced run. One earlier run showed an unexpected open popover on relaunch. Verify manually on a clean account. Permissions, battery, resident memory, network traffic and physical hardware remain unverified.

## Profiling on a Mac

1. Build Release with Xcode into build-out and open the app there on a test Mac. Quit any other Trackedge instance. Record OS, CPU, trackpad, selected input/output, display, HUD and permissions.
2. In Activity Monitor, choose All Processes, find Trackedge and note its PID. With the menu closed, sample CPU, Memory, Real Memory and idle wakeups every five seconds for five minutes. Record average, peak and settled values. Compare sent and received bytes before and after in Network. Repeat paused. Compare Energy Impact over two minutes of pointing, scrolling and pinch with the app quit and active.
3. Use Instruments Time Profiler for two minutes of ordinary pointing and scrolling. Check HID callbacks, queue submissions, pointer gate and timers. Repeat with Pointer Hold off. Use Allocations and Leaks separately. Mark generations at launch, after opening and closing settings, after 50 slides per HUD mode, five open/cancel cycles of Calibration and five actual sleep and wake cycles. Let fades settle before each measurement. Check for a plateau in resident memory, handles, callbacks and panels.
4. For a command-line cross-check substitute the observed PID in the following commands. If macOS denies attachment, use Instruments with a local development build. Do not enable debugger entitlements on the distributed app.

```sh
open "$PWD/build-out/Trackedge.app"
pgrep -x Trackedge
PID=12345  # replace with the PID just observed
ps -p "$PID" -o pid,%cpu,rss,command
leaks "$PID"
```

5. While holding a slide, test disconnect, permission revocation, adding a second finger, crossing into center and emergency pause separately. Measure last contact to free movement with a high-speed capture or test fixture. Try a click and typing immediately after each. Check paused state, disabled tap, no repeated permission prompt and clean resume.
6. Run the permission walkthrough from a fresh account. Test a declined and approved corner action, change its binding, repeat after relaunch, and verify the approval click never runs the action. Time setup to the first volume change. Target under one minute.

### 7.1 Bug-Free QA & Acceptance Checklist

| # | Test Case | Test Procedure | Required Pass Criteria |
| :-: | :--- | :--- | :--- |
| 1 | **Palm Rejection** | Type continuously for 60 s while lightly resting both palms near bottom corners/edges. | Zero unintended volume, brightness, or corner triggers. |
| 2 | **Multi-Finger Gestures** | Perform 2-finger scroll, pinch-to-zoom, and 3-finger Mission Control swipes starting near edges. | All native macOS gestures behave identically to Trackedge being quit; state enters `.spent`. |
| 3 | **Rapid Sleep / Wake (5×)** | Sleep and wake the Mac 5 consecutive times within 2 minutes. | Trackedge resumes cleanly every time; zero duplicate callbacks, zero memory leak. |
| 4 | **External Trackpad Hot-Plug** | Connect and disconnect an external Magic Trackpad (Bluetooth & USB) while running. | Edges work immediately after reconnect; disconnecting mid-slide unfreezes cursor in ≤ 250 ms. |
| 5 | **Accessibility Revoked Mid-Run** | Revoke control in the OS-specific pane listed in the README during a slide. | No crash, no infinite retry loop; event tap stays disabled; onboarding banner reappears cleanly. |
| 6 | **Click & Keyboard Safety** | Simulate abrupt touch-frame drop mid-slide while Pointer Hold is ON. | Clicks & typing remain 100% responsive; Watchdog restores cursor movement in ≤ 250 ms. |
| 7 | **Emergency Kill Switch** | Press `⌃⌥⌘⎋` while actively holding an edge slide. | Event tap disables instantly, cursor moves freely, menu bar icon shows Paused state. |
| 8 | **Idle Resource Footprint** | Leave Mac idle for 5 minutes and inspect Activity Monitor. | `< 0.1%` CPU, `< 25 MB` RAM, `0` network bytes sent or received. |
| 9 | **Apple Music Launch Guard** | Quit all media apps, then double-tap bottom edge with Media Guard ON. | Apple Music does **not** launch; when a media app is active, Play/Pause toggles normally. |
| 10 | **Desktop Mac Backlight Check** | Test on a desktop Mac (or simulate missing keyboard backlight IOKit service). | Keyboard light is hidden and the Top picker can still select other controls. |


## Additional release checks

Test all four edges, one-edge and two-edge setups and Off. Switch devices during a slide. Confirm no step before a new touch following a reset. Try calibration during an active gesture, cancel via Escape, close the menu, sleep, disconnect and pause separately. Confirm the pointer remains free and normal actions do not run during calibration. Verify save, reset, replug, fallback identity and independent profiles. Check muted and unmuted playback, captions and the keyboard-only path on the website.
