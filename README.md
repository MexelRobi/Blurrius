# Blurrius

Real-time window focus and GPU-accelerated background blur for macOS.

Blurrius places a configurable blur layer behind your active app windows, reducing visual distractions across the desktop while keeping your active workspace clear and context visible.

## Why Blurrius?

When working with many open windows, visual noise breaks concentration. Instead of hiding inactive windows completely, Blurrius subtly blurs and tints background content in real time so you stay focused without losing spatial context.

## Features

- **Live GPU background blur:** Adjust blur radius from 2–80 px and saturation from 0–2x (including full monochrome) using Core Animation's `CABackdropLayer` and `CAFilter`.
- **Ambient Mode:** Add a soft, Gaussian-feathered blur halo around the active window.
- **App Groups:** Keep related apps focused together above the blur layer.
- **Flashlight Peek:** Hold Control to reveal a smooth, soft-edged radial cutout that follows the cursor.
- **Film Grain and Color Tint:** Add deterministic procedural grain and a customizable color tint with smooth real-time updates.
- **Focus Mode Timer:** Start a distraction-free lock countdown overlay directly from the menu or via the `blurrius://` URL scheme.
- **Click-Through Protection:** The first click on a blurred background window focuses it cleanly without triggering an accidental in-window action.
- **System UI Auto-Hide:** Optionally hide the macOS Dock and Menu Bar while Blurrius is active.

## Use Cases

- Programming and debugging across grouped tools
- Writing and research
- Design and creative work
- Timed deep focus sessions

## Focus Mode via URL

Blurrius supports automation and scripting through the `blurrius://` URL scheme.

### Start Focus

```text
blurrius://focus
blurrius://focus?duration=300
blurrius://focus?hours=1&minutes=30&title=Deep%20Work&message=No%20distractions&icon=brain.head.profile
```

Supported parameters for `focus`:

- `duration` / `length` / `seconds` / `s`
- or combined: `hours` / `h`, `minutes` / `m`, `seconds` / `sec`
- `title`
- `message` (`text`, `subtitle`)
- `icon` (`symbol`, `sf`)
- `finishedText` (`doneText`, `completeText`)

### Stop Focus

```text
blurrius://focus/off
blurrius://focus/disable
blurrius://off/focus
```

### Conflict Protection

If a Focus session is already active, incoming `focus` start URLs are intentionally ignored to prevent multiple sessions from overlapping or overwriting each other.

## Requirements and Permissions

- macOS 13 or later.
- Accessibility permission for window tracking, click-through protection, and global hotkeys. Enable it in **System Settings > Privacy & Security > Accessibility**.
- Global hotkey: **Command+Option+Control+B** toggles the blur overlay.

Blurrius uses Core Animation's `CABackdropLayer` and `CAFilter` for the live blur. Focus Mode relies on the included `SkyLightWindow` component, which uses private macOS APIs. Private APIs can change between macOS releases and may affect compatibility or distribution requirements.

## Build and Run

1. Open `Blurrius.xcodeproj` in Xcode.
2. Select the **Blurrius** scheme and a Mac run destination.
3. Build with **Product > Build** (Command+B), then run with **Product > Run** (Command+R).
4. Grant Accessibility permission when prompted to enable window tracking and the global hotkey.

You can also build from the repository root with:

```sh
xcodebuild -project Blurrius.xcodeproj -scheme Blurrius -configuration Debug build
```

## License

Blurrius is distributed under the MIT License. See [LICENSE](LICENSE). Vendored components may carry their own license terms; see their respective license files.

## Disclaimer

This project is provided "as is", without warranty of any kind, express or implied. The authors make no guarantees regarding the correctness, reliability, or completeness of the software. To the maximum extent permitted by applicable law, all warranties—including, but not limited to, implied warranties of merchantability, fitness for a particular purpose, and non-infringement, are disclaimed. Use this software at your own risk.
