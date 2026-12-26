# Verification record

The following checklist is a manual test plan. Its pass criteria are not results.

- 24 gesture test methods passed using a standalone Swift assertion harness because the installed command-line tools lacked XCTest. The stress test ran 10,000 cycles.
- Simulated frame loss expired the pointer gate at the 250 ms check. Simulated stale motion and the background timer also passed. No live input suppression was involved.
- The bridge resolved the required symbols and rediscovered one device across five simulated lifecycle resets. The keyboard backlight was detected. All four native tabs rendered at 320 pt.
- Both binary slices passed signature verification and startup checks on Apple Silicon, including x86_64 under Rosetta. The Intel linker ignored an arm-only libswiftCompatibilityPacks.a. No Intel hardware was tested.
- Full Xcode build, XCTest, live Accessibility controls, login registration and physical QA below still need validation.

### 7.1 Bug-Free QA & Acceptance Checklist

| # | Test Case | Test Procedure | Required Pass Criteria |
| :-: | :--- | :--- | :--- |
| 1 | **Palm Rejection** | Type continuously for 60 s while lightly resting both palms near bottom corners/edges. | Zero unintended volume, brightness, or corner triggers. |
| 2 | **Multi-Finger Gestures** | Perform 2-finger scroll, pinch-to-zoom, and 3-finger Mission Control swipes starting near edges. | All native macOS gestures behave identically to Trackedge being quit; state enters `.spent`. |
| 3 | **Rapid Sleep / Wake (5×)** | Sleep and wake the Mac 5 consecutive times within 2 minutes. | Trackedge resumes cleanly every time; zero duplicate callbacks, zero memory leak. |
| 4 | **External Trackpad Hot-Plug** | Connect and disconnect an external Magic Trackpad (Bluetooth & USB) while running. | Edges work immediately after reconnect; disconnecting mid-slide unfreezes cursor in ≤ 250 ms. |
| 5 | **Accessibility Revoked Mid-Run** | Uncheck Trackedge in System Settings → Privacy & Security → Accessibility while active. | No crash, no infinite retry loop; event tap stays disabled; onboarding banner reappears cleanly. |
| 6 | **Click & Keyboard Safety** | Simulate abrupt touch-frame drop mid-slide while Pointer Hold is ON. | Clicks & typing remain 100% responsive; Watchdog restores cursor movement in ≤ 250 ms. |
| 7 | **Emergency Kill Switch** | Press `⌃⌥⌘⎋` while actively holding an edge slide. | Event tap disables instantly, cursor moves freely, menu bar icon shows Paused state. |
| 8 | **Idle Resource Footprint** | Leave Mac idle for 5 minutes and inspect Activity Monitor. | `< 0.1%` CPU, `< 25 MB` RAM, `0` network bytes sent or received. |
| 9 | **Apple Music Launch Guard** | Quit all media apps, then double-tap bottom edge with Media Guard ON. | Apple Music does **not** launch; when a media app is active, Play/Pause toggles normally. |
| 10 | **Desktop Mac Backlight Check** | Test on a desktop Mac (or simulate missing keyboard backlight IOKit service). | Top Edge control hides gracefully in popover; zero errors logged. |
