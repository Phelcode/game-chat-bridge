# chatbridge overlay (Flutter)

A standalone transparent, always-on-top, click-through chat window for any game — including games you can't (or don't want to) mod. It never touches the game process: it only renders the bridge chat in its own window, so anti-cheat doesn't see it.

## Run

Download `chatbridge-overlay-<os>.zip` from the nightly release, or build from source:

```
flutter create --platforms=windows,linux,macos --project-name chatbridge_overlay .
bash scripts/patch_linux_transparency.sh   # Linux only: RGBA visual for transparency
flutter pub get
flutter build windows --release            # or linux / macos
```

Windows: `build/windows/x64/runner/Release/chatbridge_overlay.exe`
Linux: `build/linux/x64/release/bundle/chatbridge_overlay`
macOS: `build/macos/Build/Products/Release/chatbridge_overlay.app`

## Use

- Settings (gear icon, or first run): relay URL, room, password, name, global hotkey, opacity, max lines. Saved to the app support dir (`chatbridge_overlay.json`).
- The window starts **locked** (click-through): the game gets all input, chat is visible.
- Press the global hotkey (default `ctrl+alt+c`) to unlock: the window captures the mouse, the input box is focused, type + Enter to send. Press the hotkey again (or the lock icon) to re-lock.
- Drag the title bar to move, the bottom-right corner to resize. Geometry persists.
- Run the game in **borderless windowed** so the overlay shows over it. On Linux/X11 transparency needs a compositing WM; Wayland cannot show overlays.
